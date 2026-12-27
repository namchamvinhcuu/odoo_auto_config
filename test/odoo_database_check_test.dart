// Kiểm tra cuối trước `odoo-bin -i base`, với script Python thật của app. Module
// `psycopg2` là bản giả trong thư mục tạm: nó ghi lại tham số kết nối và trả lời
// theo `answer.json`, không mở kết nối nào.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/services/odoo_conf_service.dart';
import 'package:odoo_auto_config/services/odoo_database_check.dart';
import 'package:odoo_auto_config/services/odoo_launch_config_service.dart';
import 'package:odoo_auto_config/services/postgres_service.dart';
import 'package:path/path.dart' as p;

import 'support/folders.dart';

const _psycopg2 = '''
import json, os

class Error(Exception):
    pass

_here = os.path.dirname(os.path.abspath(__file__))
with open(os.path.join(_here, 'answer.json')) as f:
    _answer = json.load(f)

def _record(name, value):
    with open(os.path.join(_here, name), 'w') as f:
        json.dump(value, f)

class _Cursor:
    def execute(self, sql):
        _record('sql.json', sql)
        if 'query_error' in _answer:
            raise Error(_answer['query_error'])

    def fetchone(self):
        return (_answer['tables'],)

class _Connection:
    def cursor(self):
        return _Cursor()

def connect(**kwargs):
    _record('connect.json', kwargs)
    if 'connect_error' in _answer:
        raise Error(_answer['connect_error'])
    return _Connection()
''';

/// `/usr/bin/python3`, hoặc python3 đầu tiên trên PATH.
String? _findPython() => [
      '/usr/bin/python3',
      for (final dir in (Platform.environment['PATH'] ?? '').split(':'))
        p.join(dir, 'python3'),
    ].where((path) => File(path).existsSync()).firstOrNull;

void main() {
  const password = 'p%w:d hunter2'; // secret-allow
  const server = OdooDbServer(host: 'localhost', port: 5433, user: 'boss');

  late String temp;
  late OdooLaunchConfig launch;

  setUp(() async {
    final created = await Directory.systemTemp.createTemp('oac_db_check_');
    addTearDown(() => created.delete(recursive: true));
    temp = await created.resolveSymbolicLinks();
    launch = OdooLaunchConfig(
      python: p.join(temp, 'python'),
      confPath: p.join(temp, 'odoo.conf'),
      workingDirectory: temp,
    );
  });

  Matcher unreachable(Object reason) =>
      throwsA(isA<OdooDatabaseUnreachableException>()
          .having((e) => e.reason, 'reason', reason));

  group('script', () {
    void answer(Map<String, Object> value) =>
        fill(temp, {'stub/answer.json': jsonEncode(value)});

    void writeConf(String options) =>
        fill(temp, {'odoo.conf': '[options]\n$options'});

    /// Tham số mà script đưa cho `psycopg2.connect`.
    Map<String, dynamic> connected() =>
        jsonDecode(snapshot(temp)['stub/connect.json']!)
            as Map<String, dynamic>;

    setUp(() {
      fill(temp, {'stub/psycopg2.py': _psycopg2});
      writeScript(launch.python!,
          'PYTHONPATH="$temp/stub" exec "${_findPython()}" "\$@"');
      writeConf('db_password = $password\n');
      answer({'tables': 0});
    });

    test('connects like Odoo and accepts a database without tables', () async {
      writeConf('db_password = $password\ndb_sslmode = require\n'
          'db_host = elsewhere\ndb_port = 1\ndbfilter = ^%d\$\n');

      await OdooDatabaseCheck.requireEmpty(launch, server, 'erp');

      expect(connected(), {
        'host': 'localhost',
        'port': '5433',
        'user': 'boss',
        'dbname': 'erp',
        'password': password,
        'sslmode': 'require',
        'connect_timeout': 10,
      });
      expect(jsonDecode(snapshot(temp)['stub/sql.json']!),
          PostgresService.userTableCount);
    });

    test('refuses a database with tables', () async {
      answer({'tables': 5});

      await expectLater(OdooDatabaseCheck.requireEmpty(launch, server, 'erp'),
          throwsA(isA<OtherServerDatabaseException>()
              .having((e) => e.name, 'name', 'erp')
              .having((e) => e.port, 'port', 5433)));
    });

    test('ignores False and an empty value in the conf', () async {
      writeConf('db_password = False\ndb_sslmode =\n');

      await OdooDatabaseCheck.requireEmpty(launch, server, 'erp');

      expect(connected().keys,
          unorderedEquals(['host', 'port', 'user', 'dbname', 'connect_timeout']));
    });

    test('takes the password of launch.json before the one of the conf',
        () async {
      await OdooDatabaseCheck.requireEmpty(
          launch,
          const OdooDbServer(
              host: 'localhost', port: 5433, password: 'mine'), // secret-allow
          'erp');

      expect(connected()['password'], 'mine');
    });

    // Windows: không có db_host thì Odoo nối tới localhost.
    test('uses localhost when the project names no host', () async {
      await OdooDatabaseCheck.requireEmpty(
          launch, const OdooDbServer(port: 5433), 'erp');

      expect(connected()['host'], 'localhost');
    });

    // Lỗi của configparser trích nguyên dòng trong file.
    test('does not quote a conf that cannot be parsed', () async {
      fill(temp, {'odoo.conf': 'db_password = $password\n'});

      await expectLater(
          OdooDatabaseCheck.requireEmpty(launch, server, 'erp'),
          unreachable('cannot read odoo.conf (MissingSectionHeaderError)'));
      expect(snapshot(temp), isNot(contains('stub/connect.json')));
    });

    test('gives the reason of the last address of the host', () async {
      const hint = '\n\tIs the server running on that host and accepting '
          'TCP/IP connections?\n';
      const last = 'connection to server at "localhost" (127.0.0.1), port 5433 '
          'failed: Connection refused';
      answer({
        'connect_error': 'connection to server at "localhost" (::1), port 5433 '
            'failed: No route to host$hint$last$hint',
      });

      await expectLater(OdooDatabaseCheck.requireEmpty(launch, server, 'erp'),
          unreachable(last));
    });

    test('gives the reason of a failed query', () async {
      answer({'query_error': 'permission denied for table pg_class\n'});

      await expectLater(OdooDatabaseCheck.requireEmpty(launch, server, 'erp'),
          unreachable('permission denied for table pg_class'));
    });
  }, skip: _findPython() == null ? 'no python3 on this machine' : false);

  test('refuses when the check does not end', () async {
    writeScript(launch.python!, 'exec sleep 3');

    // Rút ngắn đúng thời hạn 30 giây của lần kiểm tra.
    await runZoned(
      () => expectLater(OdooDatabaseCheck.requireEmpty(launch, server, 'erp'),
          unreachable(contains('TimeoutException'))),
      zoneSpecification: ZoneSpecification(
        createTimer: (self, parent, zone, duration, body) => parent.createTimer(
            zone,
            duration == const Duration(seconds: 30)
                ? const Duration(milliseconds: 100)
                : duration,
            body),
      ),
    );
  });
}
