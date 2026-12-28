// Regression test cho phần database của `OdooConfService`: project nối tới server
// nào (C8, C18), port nào (A16), và đổi database trong odoo.conf (C16). File là
// thật, trong thư mục tạm.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/services/odoo_conf_service.dart';
import 'package:odoo_auto_config/services/odoo_launch_config_service.dart';
import 'package:path/path.dart' as p;

import 'support/folders.dart';

void main() {
  late String temp;
  late String project;

  setUp(() async {
    final created = await Directory.systemTemp.createTemp('oac_conf_db_');
    addTearDown(() => created.delete(recursive: true));
    temp = await created.resolveSymbolicLinks();
    project = p.join(temp, 'demo');
    Directory(project).createSync();
  });

  /// Ghi launch.json chạy server với [args], và [conf] vào odoo.conf.
  void write({String? conf, List<String>? args}) => fill(project, {
        'odoo.conf': ?conf,
        if (args != null)
          '.vscode/launch.json': jsonEncode({
            'configurations': [
              {'python': 'python3', 'program': 'odoo-bin', 'args': args},
            ],
          }),
      });

  group('dbServer', () {
    Future<OdooDbServer> read() async => OdooConfService.dbServer(
        await OdooLaunchConfigService.resolve(project));

    const full = 'db_host = db.example.com\ndb_port = 5433\ndb_user = boss\n';

    for (final (name, conf, args, host, port, user, password) in [
      ('no conf', null, null, '', null, 'odoo', null),
      ('a conf without any line', '[options]\n', null, '', 5432, 'odoo', null),
      ('every line', full, null, 'db.example.com', 5433, 'boss', null),
      (
        'False as not set',
        'db_host = False\ndb_port = False\ndb_user = False\n',
        null,
        '',
        5432,
        'odoo',
        null,
      ),
      (
        'only lines that are not commented',
        '; db_host = a\n#db_port = 1\n; db_user = b\nmy_db_port = 2\n$full',
        null,
        'db.example.com',
        5433,
        'boss',
        null,
      ),
      (
        'colons, tabs and CRLF',
        'db_host : h\r\n\tdb_port\t:\t5434\r\ndb_user:u\r\n',
        null,
        'h',
        5434,
        'u',
        null,
      ),
      // ConfigParser của Odoo đổi mọi khóa thành chữ thường.
      (
        'keys in any case',
        'DB_HOST = h\nDb_Port = 5434\ndb_USER = u\n',
        null,
        'h',
        5434,
        'u',
        null,
      ),
      // Fix C18: giá trị trống không được lấy dòng tiếp theo.
      (
        'empty values',
        'db_host =\ndb_port =\ndb_user =\nlimit = 9\n',
        null,
        '',
        5432,
        'odoo',
        null,
      ),
      (
        'long options of launch.json before the conf',
        full,
        ['--db_host', 'localhost', '--db_port=5440', '--db_user', 'me'],
        'localhost',
        5440,
        'me',
        null,
      ),
      (
        'short options of launch.json before the conf',
        full,
        ['-r', 'me', '-w', 'pw'],
        'db.example.com',
        5433,
        'me',
        'pw',
      ),
      (
        'options of launch.json without a conf',
        null,
        ['--db_port', '5440'],
        '',
        5440,
        'odoo',
        null,
      ),
    ]) {
      test('reads $name', () async {
        write(conf: conf, args: args);

        final server = await read();

        expect((server.host, server.port, server.user, server.password),
            (host, port, user, password));
      });
    }

    test('throws when the conf cannot be read, instead of using the defaults',
        () async {
      write(conf: full, args: ['-c', 'missing.conf']);

      await expectLater(read(), throwsA(isA<FileSystemException>()));
    });

    for (final (name, conf, args) in [
      ('the conf', 'db_host = localhost\ndb_port = 5433 ; mine\n', null),
      ('launch.json', full, ['--db_port=abc']),
    ]) {
      test('throws when db_port of $name is not a number, instead of using 5432',
          () async {
        write(conf: conf, args: args);

        await expectLater(read(), throwsFormatException);
      });
    }

    for (final (name, server, args) in [
      (
        'every value',
        const OdooDbServer(
            host: '127.0.0.1', port: 5433, user: 'boss', password: 'pw'),
        [
          '--db_host=127.0.0.1', '--db_port=5433', '--db_user=boss', //
          '--db_password=pw',
        ],
      ),
      (
        'localhost and the default user when nothing is set',
        const OdooDbServer(port: 5432),
        ['--db_host=localhost', '--db_port=5432', '--db_user=odoo'],
      ),
      (
        'no port when it is not known',
        const OdooDbServer(),
        ['--db_host=localhost', '--db_user=odoo'],
      ),
    ]) {
      test('the options for odoo-bin name $name', () {
        expect(server.args, args);
      });
    }

    for (final (host, local) in [
      ('', true),
      ('localhost', true),
      ('LocalHost', true),
      ('127.0.0.1', true),
      ('::1', true),
      ('192.168.1.5', false),
      ('localhost.example.com', false),
    ]) {
      test('the host "$host" is ${local ? 'this' : 'another'} machine', () {
        expect(OdooDbServer(host: host).isLocal, local);
      });
    }
  });

  group('readPorts', () {
    for (final (name, conf, args, http, longpolling) in [
      ('nothing without a conf', null, null, null, null),
      (
        'the real lines below commented ones',
        '; http_port = 1\n#longpolling_port = 2\nxhttp_port = 3\n'
            'http_port = 8170\nlongpolling_port = 8171\n',
        null,
        8170,
        8171,
      ),
      ('gevent_port', 'gevent_port = 8172\n', null, null, 8172),
      (
        'launch.json before the conf',
        'http_port = 8170\ngevent_port = 8172\n',
        ['--http-port=9000', '--gevent-port', '9001'],
        9000,
        9001,
      ),
    ]) {
      test('reads $name', () async {
        write(conf: conf, args: args);

        expect(await OdooConfService.readPorts(project),
            (http: http, longpolling: longpolling));
      });
    }

    test('reads the conf named by launch.json, not odoo.conf', () async {
      write(conf: 'http_port = 1\n', args: ['-c', 'config/dev.conf']);
      fill(project, {'config/dev.conf': 'http_port = 8170\n'});

      expect(await OdooConfService.readPorts(project),
          (http: 8170, longpolling: null));
    });
  });

  group('setDatabase', () {
    String conf() => snapshot(project)['odoo.conf']!;

    for (final (name, before, after) in [
      (
        'both lines, keeping comments, other keys, other bytes and CRLF',
        '; db_name = c\r\n#dbfilter = c\r\ndb_name = False\r\nmy_db_name = k\r\n'
            'db_name_old = k\r\ndbfilter = ^.*\$\r\nx = \xc3\xa9\t \r\nlast = 1',
        '; db_name = c\r\n#dbfilter = c\r\ndb_name = erp\r\nmy_db_name = k\r\n'
            'db_name_old = k\r\ndbfilter = ^erp.*\$\r\nx = \xc3\xa9\t \r\nlast = 1',
      ),
      (
        'keys in any case',
        'DB_NAME = False\nDbFilter = ^.*\$\n',
        'DB_NAME = erp\nDbFilter = ^erp.*\$\n',
      ),
      ('only db_name', 'db_name=\nx = 1\n', 'db_name=erp\nx = 1\n'),
      ('only dbfilter', '\tdbfilter : a\n', '\tdbfilter : ^erp.*\$\n'),
    ]) {
      test('writes $name', () async {
        write(conf: before);

        expect(await OdooConfService.setDatabase(project, 'erp'),
            OdooDbUpdate.updated);

        expect(conf(), after);
      });
    }

    for (final (name, content) in [
      ('neither line', 'http_port = 8069\n'),
      ('only commented lines', '; db_name = a\n# dbfilter = b\n'),
    ]) {
      test('says so when the conf has $name', () async {
        write(conf: content);

        expect(await OdooConfService.setDatabase(project, 'erp'),
            OdooDbUpdate.lineMissing);

        expect(conf(), content);
      });
    }

    for (final (args, expected) in [
      (['-d', 'other'], OdooDbUpdate.fixedByLaunchJson),
      (['--database=other'], OdooDbUpdate.fixedByLaunchJson),
      (['--db-filter=^erp\$'], OdooDbUpdate.fixedByLaunchJson),
      (['-d', 'erp'], OdooDbUpdate.updated),
    ]) {
      test('writes the conf and returns ${expected.name} with $args in '
          'launch.json', () async {
        write(conf: 'db_name = False\n', args: args);

        expect(await OdooConfService.setDatabase(project, 'erp'), expected);

        expect(conf(), 'db_name = erp\n');
      });
    }

    test('creates nothing without a conf', () async {
      expect(await OdooConfService.setDatabase(project, 'erp'),
          OdooDbUpdate.noConf);

      expect(snapshot(project), isEmpty);
    });
  });
}
