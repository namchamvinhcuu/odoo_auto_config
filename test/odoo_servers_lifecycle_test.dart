// Regression test cho bug C5, C6: khởi động lại một server thì app mất dấu nó (server
// cũ dừng chậm, hoặc bấm hai lần), và một port bị chương trình khác giữ vẫn được báo
// "ready". Server là tiến trình thật, xem `support/fake_odoo.dart`.
@TestOn('!windows')
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/providers/odoo_servers_provider.dart';
import 'package:odoo_auto_config/services/odoo_launch_config_service.dart';

import 'support/fake_odoo.dart';

void main() {
  late FakeOdoo odoo;
  late ProviderContainer container;
  late RunningServersNotifier servers;
  late String demo;

  /// Mọi trạng thái, và mọi PID từng được theo dõi, của từng project.
  late Map<String, List<OdooServerStatus>> statuses;
  late Map<String, Set<int>> pids;

  /// Chạy ngay khi một project chuyển sang `starting`.
  void Function(String path)? onStarting;

  setUp(() async {
    odoo = await FakeOdoo.create();
    demo = odoo.project('demo');
    statuses = {};
    pids = {};
    onStarting = null;
    container = ProviderContainer();
    addTearDown(container.dispose);
    container.listen(runningServersProvider, (_, next) {
      for (final MapEntry(key: path, value: server) in next.entries) {
        final seen = statuses[path] ??= [];
        if (seen.lastOrNull != server.status) {
          seen.add(server.status);
          if (server.status == OdooServerStatus.starting) {
            onStarting?.call(path);
          }
        }
        if (server.pid case final pid?) (pids[path] ??= {}).add(pid);
      }
    });
    servers = container.read(runningServersProvider.notifier);
  });

  OdooServerState state(String path) =>
      container.read(runningServersProvider)[path] ?? const OdooServerState();

  Future<int> launch(String path, OdooLaunchConfig config) async {
    await servers.launch(path, config);
    final pid = state(path).pid;
    if (pid == null) fail('server không chạy: ${state(path).logs}');
    await odoo.waitUp(path, pid);
    return pid;
  }

  void expectOnlyTracked(String path, int pid) {
    expect(odoo.alive(path), {pid});
    expect(state(path).pid, pid);
    expect(state(path).isActive, isTrue);
    expect(servers.isRunning(path), isTrue);
  }

  void expectStopped(String path) {
    expect(odoo.alive(path), isEmpty);
    expect(state(path).status, OdooServerStatus.stopped);
    expect(state(path).pid, isNull);
    expect(servers.isRunning(path), isFalse);
  }

  final exited = contains(contains('process exited'));

  group('restart', () {
    test('of a server that is slow to stop keeps the new one tracked', () async {
      final config = odoo.config(demo, options: ['term=ignore']);
      final old = await launch(demo, config);

      final current = await launch(demo, config);

      expect(current, isNot(old));
      expectOnlyTracked(demo, current);
      expect(state(demo).logs, isNot(exited));

      await servers.stop(demo);
      expectStopped(demo);
    });

    test('asked for three times starts only the newest', () async {
      final old = await launch(demo, odoo.config(demo));

      await Future.wait([
        for (final n in ['one', 'two', 'three'])
          servers.launch(demo, odoo.config(demo, options: ['say=$n'])),
      ]);

      final current = state(demo).pid!;
      await odoo.waitUp(demo, current);
      await waitFor('log', () => state(demo).logs.contains('three'));
      expectOnlyTracked(demo, current);
      expect(pids[demo], {old, current});
    });

    // Lần thứ hai đến khi lần thứ nhất còn đang chờ server cũ dừng.
    test('asked for again during a restart leaves one server', () async {
      final config = odoo.config(demo, options: ['term=ignore']);
      final old = await launch(demo, config);

      final first = servers.launch(demo, config);
      await waitFor('server cũ đang dừng', () => !servers.isRunning(demo));
      await Future.wait([first, servers.launch(demo, config)]);

      final current = state(demo).pid!;
      await odoo.waitUp(demo, current);
      expectOnlyTracked(demo, current);
      expect(pids[demo], {old, current});
    });
  });

  group('stop', () {
    test('of a running server leaves no "exited" line', () async {
      await launch(demo, odoo.config(demo));

      await servers.stop(demo);

      expectStopped(demo);
      expect(state(demo).logs, isNot(exited));
      expect(state(demo).logs.last, '[-] Server stopped.');
    });

    test('right after a launch starts nothing', () async {
      final started = servers.launch(demo, odoo.config(demo));
      await Future.wait([started, servers.stop(demo)]);

      expect(pids[demo], isNull);
      expect(odoo.alive(demo), isEmpty);
      expect(state(demo).isActive, isFalse);
    });

    test('while the old server of a restart is stopping', () async {
      final config = odoo.config(demo, options: ['term=ignore']);
      final old = await launch(demo, config);

      final restarted = servers.launch(demo, config);
      await waitFor('server cũ đang dừng', () => !servers.isRunning(demo));
      await Future.wait([restarted, servers.stop(demo)]);

      expectStopped(demo);
      expect(pids[demo], {old});
    });

    test('during the port check starts nothing', () async {
      late Future<void> stopped;
      onStarting = (path) => stopped = servers.stop(path);

      await servers.launch(
          demo, odoo.config(demo, port: await freePort()));
      await stopped;

      expectStopped(demo);
      expect(pids[demo], isNull);
    });

    // Không có port để kiểm tra, nên lúc microtask chạy thì tiến trình đang được tạo.
    test('while the process is being created', () async {
      final stopped = Completer<void>();
      onStarting = (path) =>
          scheduleMicrotask(() => stopped.complete(servers.stop(path)));

      await servers.launch(demo, odoo.config(demo));
      await stopped.future;

      expect(pids[demo], hasLength(1));
      expectStopped(demo);
    });

    test('then a start without waiting for it', () async {
      final config = odoo.config(demo, options: ['term=ignore']);
      final old = await launch(demo, config);

      unawaited(servers.stop(demo));
      final current = await launch(demo, config);

      expect(current, isNot(old));
      expectOnlyTracked(demo, current);
    });
  });

  group('port', () {
    /// Giữ một port trong tiến trình của test. Trả về số lần có người kết nối.
    Future<({ServerSocket socket, List<Socket> clients})> hold(int port,
        {void Function(ServerSocket)? onClient}) async {
      final socket = await ServerSocket.bind('127.0.0.1', port);
      addTearDown(socket.close);
      final clients = <Socket>[];
      socket.listen((client) {
        clients.add(client);
        client.destroy();
        onClient?.call(socket);
      });
      return (socket: socket, clients: clients);
    }

    test('held by another program: starts nothing and names the owner',
        () async {
      final (:socket, clients: _) = await hold(0);
      final port = socket.port;
      final config = odoo.config(demo, port: port);

      await servers.launch(demo, config);

      expect(state(demo).status, OdooServerStatus.error);
      expect(state(demo).logs.last,
          allOf(contains('Port $port '), contains('(PID $pid)')));
      expect(pids[demo], isNull);
      expect(odoo.alive(demo), isEmpty);
      expect(statuses[demo], isNot(contains(OdooServerStatus.ready)));

      await socket.close();
      expectOnlyTracked(demo, await launch(demo, config));
    });

    test('held by the server itself is not reported as busy', () async {
      final port = await freePort();
      final config = odoo.config(demo,
          options: ['term=ignore', 'listen=$port'], port: port);
      await launch(demo, config);
      await waitFor('ready', () => state(demo).status == OdooServerStatus.ready);
      expect(state(demo).logs, contains('[+] Server is up on port $port.'));

      final current = await launch(demo, config);

      expectOnlyTracked(demo, current);
      expect(statuses[demo], isNot(contains(OdooServerStatus.error)));
    });

    // Một worker chết sau server cũ còn giữ port thêm một lúc.
    test('freed a moment after the old server stopped', () async {
      final port = await freePort();
      final config = odoo.config(demo,
          options: ['say=HTTP service running'], port: port);
      await launch(demo, config);
      await waitFor('ready', () => state(demo).status == OdooServerStatus.ready);
      final (socket: _, :clients) =
          await hold(port, onClient: (socket) => socket.close());

      final current = await launch(demo, config);

      expect(clients, hasLength(1));
      expectOnlyTracked(demo, current);
    });

    test('still held after a restart: error, and the old server is gone',
        () async {
      final port = await freePort();
      final config = odoo.config(demo,
          options: ['say=HTTP service running'], port: port);
      final old = await launch(demo, config);
      await waitFor('ready', () => state(demo).status == OdooServerStatus.ready);
      final (socket: _, :clients) = await hold(port);

      await servers.launch(demo, config);

      expect(state(demo).status, OdooServerStatus.error);
      expect(state(demo).pid, isNull);
      expect(odoo.alive(demo), isEmpty);
      expect(pids[demo], {old});
      expect(clients, hasLength(5));
    });
  });

  group('a server that ends by itself', () {
    for (final (code, status) in [
      (3, OdooServerStatus.error),
      (0, OdooServerStatus.stopped),
    ]) {
      test('with code $code is $status', () async {
        await servers.launch(demo, odoo.config(demo, options: ['exit=$code']));
        await waitFor('server thoát', () => !servers.isRunning(demo));

        expect(state(demo).status, status);
        expect(state(demo).pid, isNull);
        expect(state(demo).logs.last, contains('exited (code $code)'));

        expectOnlyTracked(demo, await launch(demo, odoo.config(demo)));
      });
    }

    test('that cannot be started is an error, and can be started later',
        () async {
      await servers.launch(
          demo,
          OdooLaunchConfig(
              python: '${odoo.root}/no-python',
              odooBin: odoo.script,
              workingDirectory: demo));

      expect(state(demo).status, OdooServerStatus.error);
      expect(servers.isRunning(demo), isFalse);
      expectOnlyTracked(demo, await launch(demo, odoo.config(demo)));
    });
  });

  test('two projects do not wait for each other', () async {
    final other = odoo.project('other');
    await launch(demo, odoo.config(demo, options: ['term=ignore']));

    var stopped = false;
    final stopping = servers.stop(demo).then((_) => stopped = true);
    await servers.launch(other, odoo.config(other));

    expect(stopped, isFalse);
    await stopping;
    expectStopped(demo);
    await odoo.waitUp(other, state(other).pid!);
    expectOnlyTracked(other, state(other).pid!);
  });

  test('stopAll stops every server and starts nothing any more', () async {
    final stubborn = odoo.project('stubborn');
    final prefork = odoo.project('prefork');
    final queued = odoo.project('queued');
    final checking = odoo.project('checking');
    final afterwards = odoo.project('afterwards');
    await Future.wait([
      launch(demo, odoo.config(demo)),
      launch(stubborn, odoo.config(stubborn, options: ['term=ignore'])),
      launch(prefork, odoo.config(prefork, options: ['worker=ignore'])),
    ]);
    final checked = Completer<void>();
    onStarting = (path) => path == checking ? checked.complete() : null;
    final port = await freePort();
    final before = {demo: {...?pids[demo]}, stubborn: {...?pids[stubborn]}};
    final launches = [
      servers.launch(checking, odoo.config(checking, port: port)),
    ];
    await checked.future;
    launches
      ..add(servers.launch(queued, odoo.config(queued)))
      ..add(servers.launch(stubborn, odoo.config(stubborn)));

    final elapsed = Stopwatch()..start();
    final stopping = servers.stopAll();
    launches
      ..add(servers.launch(demo, odoo.config(demo)))
      ..add(servers.launch(afterwards, odoo.config(afterwards)));
    await stopping;
    // `AppShutdown` chờ tối đa 3 giây.
    expect(elapsed.elapsed, lessThan(const Duration(seconds: 3)));

    await Future.wait(launches);
    await servers.launch(afterwards, odoo.config(afterwards));
    await odoo.waitDead();
    for (final path in [
      demo,
      stubborn,
      prefork,
      queued,
      checking,
      afterwards,
    ]) {
      expect(state(path).isActive, isFalse, reason: path);
      expect(servers.isRunning(path), isFalse, reason: path);
    }
    expect({demo: pids[demo], stubborn: pids[stubborn]}, before);
    expect(pids.keys, unorderedEquals([demo, stubborn, prefork]));
  });
}
