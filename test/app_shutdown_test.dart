// `AppShutdown`: đường thoát duy nhất của app. Regression test cho bug C7: app thoát
// mà không dừng server Odoo và không chờ lần lưu config đang dở.
//
// Config nằm trong thư mục tạm, xem `support/redirect_config_io.dart`. `exitApp`
// luôn là bản giả, trừ test cuối: nó thoát thật, trong một tiến trình khác.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/services/app_shutdown.dart';
import 'package:odoo_auto_config/services/storage_service.dart';
import 'package:path/path.dart' as p;

import 'support/fake_odoo.dart';
import 'support/home_io.dart';
import 'support/redirect_config_io.dart';

void main() {
  late File config;
  late HomeIO io;

  /// Mọi việc đã xảy ra, theo thứ tự.
  late List<String> events;

  setUp(() async {
    final created = await Directory.systemTemp.createTemp('oac_shutdown_');
    final temp = Directory(await created.resolveSymbolicLinks());
    addTearDown(() => temp.delete(recursive: true));
    config = File(p.join(temp.path, configFileName));
    io = HomeIO(temp.path)..checkRedirected();
    IOOverrides.global = io;
    addTearDown(() => IOOverrides.global = null);
    addTearDown(() => StorageService.lastSaveError.value = null);

    events = [];
    final stopServers = AppShutdown.stopServers;
    final exitApp = AppShutdown.exitApp;
    addTearDown(() {
      AppShutdown.stopServers = stopServers;
      AppShutdown.exitApp = exitApp;
      AppShutdown.reset();
    });
    AppShutdown.reset();
    AppShutdown.stopServers = () async => events.add('stop');
    AppShutdown.exitApp = (code) => events.add('exit $code');
    io.onInstanceFile = () async => events.add('cleanup');
  });

  List<Object?> savedPaths() => [
        for (final entry
            in (jsonDecode(config.readAsStringSync()) as Map)['projects'])
          (entry as Map)['path'],
      ];

  /// Mọi lần lưu chờ ở đây. Cuối test thì được đi tiếp, kể cả khi test đỏ, để
  /// không treo sang test sau.
  Completer<void> holdSaves() {
    final gate = Completer<void>();
    io.wrapTemp = (real) => ObservedFile(real, onWrite: (_, _) => gate.future);
    addTearDown(() async {
      if (!gate.isCompleted) gate.complete();
      await StorageService.pendingSaves();
    });
    return gate;
  }

  test('stops the servers, waits for every save, cleans up, then exits',
      () async {
    final gate = holdSaves();
    final stopping = Completer<void>();
    AppShutdown.stopServers = () {
      events.add('stop');
      return stopping.future;
    };
    late List<Object?> onDisk;
    AppShutdown.exitApp = (code) {
      onDisk = savedPaths();
      events.add('exit $code');
    };
    unawaited(StorageService.addProject({'path': '/p/one'}));
    unawaited(StorageService.addProject({'path': '/p/two'}));

    final running = AppShutdown.run();
    // Không bước nào được chạy trước khi bước trước nó xong.
    await pumpEventQueue();
    expect(events, ['stop']);
    stopping.complete();
    await pumpEventQueue();
    expect(events, ['stop']);
    gate.complete();
    await running;

    expect(events, ['stop', 'cleanup', 'exit 0']);
    expect(onDisk, ['/p/one', '/p/two']);
  });

  test('called several times, exits once', () async {
    final first = AppShutdown.run();
    final second = AppShutdown.run();
    await Future.wait([first, second]);
    await AppShutdown.run();

    expect(events, ['stop', 'cleanup', 'exit 0']);
  });

  for (final (name, stop) in <(String, Future<void> Function())>[
    ('at once', () => throw StateError('stop')),
    ('later', () async => throw StateError('stop')),
  ]) {
    test('a stop that fails $name does not keep the app open', () async {
      AppShutdown.stopServers = stop;
      unawaited(StorageService.addProject({'path': '/p/one'}));

      await AppShutdown.run();

      expect(events, ['cleanup', 'exit 0']);
      expect(savedPaths(), ['/p/one']);
    });
  }

  test('a save or a cleanup that fails does not keep the app open', () async {
    const full = FileSystemException('No space left on device');
    io.wrapTemp =
        (real) => ObservedFile(real, onWrite: (_, _) async => throw full);
    io.onInstanceFile = () async => throw full;
    var failed = false;
    unawaited(StorageService.addProject({'path': '/p/one'})
        .then<void>((_) {}, onError: (_) => failed = true));

    await AppShutdown.run();

    expect(failed, isTrue);
    expect(events, ['stop', 'exit 0']);
  });

  // `AppShutdown` đo bằng `Stopwatch`, thứ mà giờ giả không chạm tới, nên test này
  // chờ 5 giây thật.
  test('steps that never finish do not keep the app open', () async {
    final never = Completer<void>().future;
    final elapsed = Stopwatch()..start();
    late Duration cleanupAt;
    AppShutdown.stopServers = () => never;
    holdSaves();
    io.onInstanceFile = () {
      cleanupAt = elapsed.elapsed;
      return never;
    };
    unawaited(StorageService.addProject({'path': '/p/one'}));

    await AppShutdown.run().timeout(const Duration(seconds: 10));

    expect(events, ['exit 0']);
    // Mỗi bước có phần thời gian của nó, và tổng không cộng dồn.
    expect(cleanupAt, greaterThan(const Duration(milliseconds: 4400)));
    expect(elapsed.elapsed, greaterThan(const Duration(milliseconds: 4900)));
    expect(elapsed.elapsed, lessThan(const Duration(milliseconds: 5900)));
  });

  // `support/exit_app_main.dart` chạy bằng `flutter test` riêng: `AppShutdown` cần
  // Flutter, nên `dart run` không chạy được nó.
  test('really exits, and leaves no server behind', () async {
    IOOverrides.global = null;
    final odoo = await FakeOdoo.create();
    final home = Directory(p.join(odoo.root, 'home'))..createSync();
    final flutter = await Process.start(
      p.join(Platform.environment['FLUTTER_ROOT']!, 'bin', 'flutter'),
      [
        '--suppress-analytics',
        'test',
        '--no-pub',
        p.join('test', 'support', 'exit_app_main.dart'),
      ],
      environment: {'HOME': home.path, 'OAC_EXIT_ROOT': odoo.root},
    );
    addTearDown(flutter.kill);
    final output = <String>[];
    for (final stream in [flutter.stdout, flutter.stderr]) {
      stream.transform(utf8.decoder).listen(output.add);
    }
    final code = await flutter.exitCode
        .timeout(const Duration(seconds: 90), onTimeout: () => fail('$output'));

    final demo = odoo.project('demo');
    expect(odoo.servers(demo), hasLength(1), reason: '$output');
    expect(odoo.workers(demo), hasLength(1), reason: '$output');
    await odoo.waitDead();
    // `flutter test` báo lỗi vì tiến trình test biến mất giữa chừng.
    expect(code, isNot(0));
    expect(File(p.join(odoo.root, 'returned')).existsSync(), isFalse);
    final dir = p.join(home.path, '.config', 'odoo_auto_config');
    expect(File(p.join(dir, configFileName)).readAsStringSync(),
        contains('/p/one'));
    expect(Directory(p.join(dir, 'instances')).listSync(), isEmpty);
  }, skip: Platform.isWindows, timeout: const Timeout(Duration(minutes: 2)));
}
