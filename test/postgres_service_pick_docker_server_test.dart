// Regression test cho việc chọn container Postgres của project và tạo database
// trong đó.
//
// Bug cũ 1: lấy container đầu tiên trong `docker ps -a` dù project dùng port khác.
// Bug C8: đã biết `db_port` mà không container nào khớp thì vẫn lấy container đầu
// tiên, nên database được tạo nhầm chỗ. Chỉ khi không biết port mới được lấy nó.
// Bug C1: database đã có dữ liệu vẫn được khởi tạo lại.
//
// Lệnh docker là bản giả, đi qua `PostgresService.runCommand`.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/models/command_result.dart';
import 'package:odoo_auto_config/services/odoo_conf_service.dart';
import 'package:odoo_auto_config/services/postgres_service.dart';
import 'package:path/path.dart' as p;

PgServerInfo _docker(
  int port, {
  String? name,
  bool? running = true,
  PgServerSource source = PgServerSource.docker,
}) =>
    PgServerInfo(
      source: source,
      port: port,
      isReady: true,
      containerName: name,
      containerRunning: running,
    );

CommandResult _ok(String stdout) =>
    CommandResult(exitCode: 0, stdout: stdout, stderr: '');

CommandResult _error(String stderr) =>
    CommandResult(exitCode: 1, stdout: '', stderr: stderr);

void main() {
  /// Thay mọi lệnh docker bằng [answer]; `brew`, `pg_isready`… thì báo lỗi, như
  /// khi máy không có Postgres nào ngoài docker. Trả về argv của các lệnh docker.
  List<List<String>> fakeDocker(CommandResult Function(List<String> args) answer) {
    final calls = <List<String>>[];
    final original = PostgresService.runCommand;
    addTearDown(() => PostgresService.runCommand = original);
    PostgresService.runCommand = (exe, args, {workingDirectory}) async {
      if (p.basename(exe) != 'docker') return _error('not here');
      calls.add(args);
      return answer(args);
    };
    return calls;
  }

  group('PostgresService.pickRunningDockerServer', () {
    test(
        'two running docker servers, preferPort matches the SECOND -> returns '
        'the second (Fix: Import Database picked first container)', () {
      final first = _docker(55432, name: 'pg_other');
      final second = _docker(5433, name: 'pg_project');

      final picked = PostgresService.pickRunningDockerServer(
        [first, second],
        preferPort: 5433,
      );

      expect(picked, same(second));
    });

    test('preferPort null -> first running docker server', () {
      final stopped = _docker(5432, name: 'stopped', running: false);
      final first = _docker(55432, name: 'a');
      final second = _docker(5433, name: 'b');

      expect(
        PostgresService.pickRunningDockerServer([stopped, first, second]),
        same(first),
      );
    });

    // Trong mọi ca dưới đây còn một container khác đang chạy: nó không phải của
    // project, nên không được lấy thay.
    final other = _docker(55432, name: 'other');
    for (final (name, server) in [
      ('no server is on preferPort', _docker(5434, name: 'b')),
      (
        'only a stopped container is on preferPort',
        _docker(5433, name: 'stopped', running: false)
      ),
      (
        'only a local (non-docker) server is on preferPort',
        _docker(5433, name: 'looks_docker', source: PgServerSource.local)
      ),
      ('the container on preferPort has no name', _docker(5433)),
      (
        'the container on preferPort is not known to run',
        _docker(5433, name: 'unknown', running: null)
      ),
    ]) {
      test('$name -> null, not another container (Fix C8)', () {
        expect(
          PostgresService.pickRunningDockerServer([other, server],
              preferPort: 5433),
          isNull,
        );
      });
    }

    test('empty list -> null', () {
      expect(PostgresService.pickRunningDockerServer([]), isNull);
      expect(
        PostgresService.pickRunningDockerServer([], preferPort: 5433),
        isNull,
      );
    });
  });

  group('PostgresService.containerFor', () {
    /// Một dòng của `docker ps`. [port] null = container không mở port ra máy.
    String line(String name, int? port) => jsonEncode({
          'Names': name,
          'Image': 'postgres:16',
          'State': 'running',
          'Ports': port == null
              ? '5432/tcp'
              : '0.0.0.0:$port->5432/tcp, [::]:$port->5432/tcp',
        });

    List<List<String>> running(List<String> lines) =>
        fakeDocker((args) => switch (args.first) {
              'ps' => _ok(lines.join('\n')),
              'inspect' => _ok('{}'),
              _ => fail('unexpected: docker $args'),
            });

    const on5432 = OdooDbServer(host: 'localhost', port: 5432);

    // `-i base` sau đó chạy trên server thật ở 5432, không phải container này: nếu
    // ở đó đã có database cùng tên thì nó bị khởi tạo lại.
    test('a container that publishes no port is not the server on 5432',
        () async {
      running([line('unpublished', null)]);

      await expectLater(
          PostgresService.containerFor(on5432),
          throwsA(isA<NoPostgresContainerException>()
              .having((e) => e.port, 'port', 5432)));
    });

    test('a container that publishes no port does not hide the one on 5432',
        () async {
      running([line('unpublished', null), line('mine', 5432)]);

      expect(await PostgresService.containerFor(on5432), 'mine');
    });

    test('a container that publishes no port is not taken when no port is known',
        () async {
      running([line('unpublished', null), line('mine', 5440)]);

      expect(await PostgresService.containerFor(const OdooDbServer()), 'mine');
    });

    // Odoo nối qua Unix socket tới Postgres cài trên máy, không tới container.
    for (final (name, server) in [
      if (!Platform.isWindows) ('no db_host', const OdooDbServer(port: 5432)),
      (
        'a folder as db_host',
        const OdooDbServer(host: '/var/run/postgresql', port: 5432)
      ),
    ]) {
      test('refuses $name without asking docker', () async {
        final calls = running([line('mine', 5432)]);

        await expectLater(PostgresService.containerFor(server),
            throwsA(isA<LocalSocketException>()));

        expect(calls, isEmpty);
      });
    }
  });

  group('PostgresService.createDatabase', () {
    for (final name in ['postgres', 'template0', 'template1']) {
      test('refuses $name without asking docker', () async {
        final calls = fakeDocker((_) => _ok('0'));

        await expectLater(
            PostgresService.createDatabase('pg', 'odoo', name),
            throwsA(
                isA<DatabaseInUseException>().having((e) => e.name, 'name', name)));

        expect(calls, isEmpty);
      });
    }

    for (final name in [
      'prod,', 'a,b', 'dbname=x', 'postgres://h/x', '-x', '.x', 'a b', //
      'a\nb', 'cà_phê', '', 'x' * 64,
    ]) {
      test('refuses the name ${jsonEncode(name)} without asking docker',
          () async {
        final calls = fakeDocker((_) => _ok('0'));

        await expectLater(PostgresService.createDatabase('pg', 'odoo', name),
            throwsA(isA<DatabaseNameException>()));

        expect(calls, isEmpty);
      });
    }

    for (final name in ['a', '_x', '18.0-Dev_1', 'x' * 63]) {
      test('accepts the name $name', () async {
        final calls = fakeDocker((_) => _ok(''));

        expect(await PostgresService.createDatabase('pg', 'odoo', name), isTrue);

        expect(calls.single.last, name);
      });
    }

    test('counts the tables of every user schema of that database', () async {
      final calls = fakeDocker((args) => args.contains('createdb')
          ? _error('database "erp" already exists')
          : _ok('0'));

      expect(await PostgresService.createDatabase('pg', 'boss', 'erp'), isFalse);

      expect(calls, hasLength(2));
      final probe = calls.last;
      expect(probe.sublist(0, probe.length - 1), [
        'exec', 'pg', 'psql', '-X', '-U', 'boss', '-d', 'erp', //
        '-t', '-A', '-c',
      ]);
      // Câu lệnh đã chốt ở Q9 của Plan backlog-audit.
      expect(
          probe.last,
          'SELECT count(*) FROM pg_class c '
          'JOIN pg_namespace n ON n.oid = c.relnamespace '
          "WHERE c.relkind IN ('r','p') "
          "AND n.nspname NOT IN ('pg_catalog','information_schema') "
          "AND n.nspname NOT LIKE 'pg_toast%';");
    });
  });
}
