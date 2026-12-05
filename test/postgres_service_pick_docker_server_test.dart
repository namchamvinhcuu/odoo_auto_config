// Regression test cho bug: "Import Database" báo "No PostgreSQL Docker
// container running" dù Postgres đang chạy. Root cause: `_loadDatabases` lấy
// `dockerServer.first` (container đầu tiên trong `docker ps -a`); khi có 2
// container Postgres, container đầu không có role `odoo` -> psql lỗi, lỗi bị
// nuốt, danh sách rỗng. Fix: `PostgresService.pickRunningDockerServer` ưu tiên
// container có host port == `db_port` của odoo.conf.

import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/screens/odoo_projects/create_db_dialog.dart';
import 'package:odoo_auto_config/services/postgres_service.dart';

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

void main() {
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
      final first = _docker(55432, name: 'a');
      final second = _docker(5433, name: 'b');

      expect(
        PostgresService.pickRunningDockerServer([first, second]),
        same(first),
      );
    });

    test('preferPort with no match -> first running docker server', () {
      final first = _docker(55432, name: 'a');
      final second = _docker(5433, name: 'b');

      expect(
        PostgresService.pickRunningDockerServer([first, second],
            preferPort: 9999),
        same(first),
      );
    });

    test('stopped container is ignored even when its port matches', () {
      final stopped = _docker(5433, name: 'stopped', running: false);
      final running = _docker(55432, name: 'running');

      expect(
        PostgresService.pickRunningDockerServer([stopped, running],
            preferPort: 5433),
        same(running),
      );
    });

    test('only a stopped container -> null', () {
      final stopped = _docker(5433, name: 'stopped', running: false);

      expect(
        PostgresService.pickRunningDockerServer([stopped], preferPort: 5433),
        isNull,
      );
    });

    test('local (non-docker) server is ignored even when its port matches',
        () {
      final local = _docker(5433,
          name: 'looks_docker', source: PgServerSource.local);
      final docker = _docker(55432, name: 'real');

      expect(
        PostgresService.pickRunningDockerServer([local, docker],
            preferPort: 5433),
        same(docker),
      );
    });

    test('containerName null is ignored even when its port matches', () {
      final noName = _docker(5433, name: null);
      final named = _docker(55432, name: 'named');

      expect(
        PostgresService.pickRunningDockerServer([noName, named],
            preferPort: 5433),
        same(named),
      );
    });

    test('containerRunning null is ignored even when its port matches', () {
      final unknown = _docker(5433, name: 'unknown', running: null);
      final running = _docker(55432, name: 'running');

      expect(
        PostgresService.pickRunningDockerServer([unknown, running],
            preferPort: 5433),
        same(running),
      );
    });

    test('empty list -> null', () {
      expect(PostgresService.pickRunningDockerServer([]), isNull);
      expect(
        PostgresService.pickRunningDockerServer([], preferPort: 5433),
        isNull,
      );
    });
  });

  group('CreateDbDialog.dbPort', () {
    test('stays constructible without dbPort (default null) and with it', () {
      final without = CreateDbDialog(
        defaultName: 'db',
        dbUser: 'odoo',
        projectPath: '/tmp/p',
        onCreated: (_) {},
      );
      final withPort = CreateDbDialog(
        defaultName: 'db',
        dbUser: 'odoo',
        dbPort: 5433,
        projectPath: '/tmp/p',
        onCreated: (_) {},
      );

      expect(without.dbPort, isNull);
      expect(withPort.dbPort, 5433);
    });
  });
}
