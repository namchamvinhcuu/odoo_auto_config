// Unit test cho `OdooConfService.updatePorts`: đổi port trong odoo.conf thật
// (thư mục tạm). Bug cũ: chỉ mở `<project>/odoo.conf` (bỏ sót `config/` và conf
// mà launch.json chỉ định), và regex không neo đầu dòng nên sửa nhầm dòng
// comment / key có tiền tố.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/services/odoo_conf_service.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory root;
  late Directory project;
  late File rootConf;
  late File nestedConf;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('odoo_conf_service_test_');
    project = await Directory(p.join(root.path, 'demo')).create();
    rootConf = File(p.join(project.path, 'odoo.conf'));
    nestedConf = File(p.join(project.path, 'config', 'odoo.conf'));
    await nestedConf.parent.create();
  });

  tearDown(() => root.delete(recursive: true));

  Future<OdooPortUpdate> update() => OdooConfService.updatePorts(project.path,
      httpPort: 8169, longpollingPort: 8172);

  Future<void> writeLaunch(List<String> args) async {
    final file = File(p.join(project.path, '.vscode', 'launch.json'));
    await file.parent.create();
    await file.writeAsString(jsonEncode({
      'configurations': [
        {'python': 'python3', 'program': 'odoo-bin', 'args': args},
      ],
    }));
  }

  Matcher isUpdate(
          {required bool http,
          required bool longpolling,
          String? outsideConf,
          int? launchHttpPort,
          int? launchLongpollingPort}) =>
      isA<OdooPortUpdate>()
          .having((u) => u.http, 'http', http)
          .having((u) => u.longpolling, 'longpolling', longpolling)
          .having((u) => u.outsideConf, 'outsideConf', outsideConf)
          .having((u) => u.launchHttpPort, 'launchHttpPort', launchHttpPort)
          .having((u) => u.launchLongpollingPort, 'launchLongpollingPort',
              launchLongpollingPort);

  const ports = 'http_port = 8069\nlongpolling_port = 8072\n';
  const newPorts = 'http_port = 8169\nlongpolling_port = 8172\n';

  group('chọn file', () {
    test('có cả hai → chỉ sửa odoo.conf ở gốc', () async {
      await rootConf.writeAsString(ports);
      await nestedConf.writeAsString(ports);

      expect(await update(), isUpdate(http: true, longpolling: true));
      expect(await rootConf.readAsString(), newPorts);
      expect(await nestedConf.readAsString(), ports);
    });

    test('file gốc không có dòng port nào vẫn được ưu tiên', () async {
      await rootConf.writeAsString('[options]\n');
      await nestedConf.writeAsString(ports);

      expect(await update(), isUpdate(http: false, longpolling: false));
      expect(await nestedConf.readAsString(), ports);
    });

    test('không có file gốc → sửa config/odoo.conf', () async {
      await nestedConf.writeAsString(ports);

      expect(await update(), isUpdate(http: true, longpolling: true));
      expect(await nestedConf.readAsString(), newPorts);
      expect(await rootConf.exists(), isFalse);
    });

    // Không có conf thì không thiếu dòng nào; port trong launch.json vẫn thắng.
    for (final (args, http, longpolling) in [
      (null, null, null),
      (['--dev', 'xml'], null, null),
      (['--http-port=9000'], 9000, null),
      (['--gevent-port', '9072'], null, 9072),
      (['-p', '9000', '--longpolling-port=9072'], 9000, 9072),
    ]) {
      test('không có conf, launch.json: $args → $http / $longpolling, không tạo '
          'file', () async {
        if (args != null) await writeLaunch(args);

        expect(
            await update(),
            isUpdate(
                http: true,
                longpolling: true,
                launchHttpPort: http,
                launchLongpollingPort: longpolling));
        expect(await rootConf.exists(), isFalse);
        expect(await nestedConf.exists(), isFalse);
      });
    }

    for (final (name, args) in <(String, List<String> Function(String abs))>[
      ('-c tương đối', (_) => ['-c', 'config/dev.conf']),
      ('-c tuyệt đối', (abs) => ['--dev', 'xml', '-c', abs]),
      (
        r'-c ${workspaceFolder}',
        (_) => ['-c', r'${workspaceFolder}/config/dev.conf']
      ),
      ('--config tương đối', (_) => ['--config', 'config/dev.conf']),
      ('--config tuyệt đối', (abs) => ['--config', abs]),
      ('--config=tương đối', (_) => ['--config=config/dev.conf']),
      ('--config=tuyệt đối', (abs) => ['--dev', 'xml', '--config=$abs']),
    ]) {
      test('launch.json $name → sửa conf đó, không sửa odoo.conf', () async {
        final devConf = File(p.join(project.path, 'config', 'dev.conf'));
        await devConf.writeAsString(ports);
        await rootConf.writeAsString(ports);
        await nestedConf.writeAsString(ports);
        await writeLaunch(args(devConf.path));

        expect(await update(), isUpdate(http: true, longpolling: true));
        expect(await devConf.readAsString(), newPorts);
        expect(await rootConf.readAsString(), ports);
        expect(await nestedConf.readAsString(), ports);
      });
    }

    for (final (name, arg) in <(String, String Function(String abs))>[
      ('tuyệt đối', (abs) => abs),
      ('tương đối ..', (_) => '../shared.conf'),
      (r'${workspaceFolder}/..', (_) => r'${workspaceFolder}/../shared.conf'),
    ]) {
      test('conf ngoài project ($name) → không sửa gì, trả về path', () async {
        final shared = File(p.join(root.path, 'shared.conf'));
        await shared.writeAsString(ports);
        await rootConf.writeAsString(ports);
        await writeLaunch([
          ...['-c', arg(shared.path)],
          ...['--http-port', '9000', '--gevent-port', '9072'],
        ]);

        expect(
            await update(),
            isUpdate(
                http: false,
                longpolling: false,
                outsideConf: shared.path,
                launchHttpPort: 9000,
                launchLongpollingPort: 9072));
        expect(await shared.readAsString(), ports);
        expect(await rootConf.readAsString(), ports);
      });
    }

    // User sửa file đó bằng tay: port nào đã có trong đó thì Odoo đã nhận.
    for (final (name, content, http, longpolling) in [
      ('đã có cả hai port', newPorts, true, true),
      ('dùng gevent_port', 'http_port = 8169\ngevent_port = 8172\n', true, true),
      ('chỉ có HTTP port', 'http_port = 8169\nlongpolling_port = 8072\n', true, false),
      ('chỉ có longpolling', 'http_port = 8069\nlongpolling_port = 8172\n', false, true),
      ('có port trong dòng comment', ';http_port = 8169\n', false, false),
      ('không đọc được', null, false, false),
    ]) {
      test('conf ngoài project $name → http $http, longpolling $longpolling, '
          'không ghi', () async {
        final shared = File(p.join(root.path, 'shared.conf'));
        final bytes = content == null ? [0xff] : utf8.encode(content);
        await shared.writeAsBytes(bytes);
        final old = DateTime(2020);
        await shared.setLastModified(old);
        await writeLaunch(['-c', shared.path]);

        expect(
            await update(),
            isUpdate(
                http: http,
                longpolling: longpolling,
                outsideConf: shared.path));
        expect(await shared.readAsBytes(), bytes);
        expect(await shared.lastModified(), old);
      });
    }

    test('thư mục khác có tên bắt đầu giống project → vẫn là bên ngoài',
        () async {
      final sibling = File(p.join('${project.path}-2', 'odoo.conf'));
      await sibling.parent.create();
      await sibling.writeAsString(ports);
      await writeLaunch(['-c', sibling.path]);

      expect((await update()).outsideConf, sibling.path);
      expect(await sibling.readAsString(), ports);
    });

    for (final arg in ['config/missing.conf', r'${workspaceFolder}/x.conf']) {
      test('-c $arg không tồn tại → ném lỗi, không sửa odoo.conf', () async {
        await rootConf.writeAsString(ports);
        await writeLaunch(['-c', arg]);

        await expectLater(
            update(),
            throwsA(isA<PathNotFoundException>()
                .having((e) => e.path, 'path', endsWith(p.basename(arg)))));
        expect(await rootConf.readAsString(), ports);
      });
    }

    test('launch.json có dòng comment // → vẫn sửa conf mà nó chỉ định',
        () async {
      final devConf = File(p.join(project.path, 'config', 'dev.conf'));
      await devConf.writeAsString(ports);
      await rootConf.writeAsString(ports);
      await writeLaunch(['-c', 'config/dev.conf']);
      final launch = File(p.join(project.path, '.vscode', 'launch.json'));
      await launch
          .writeAsString('// VSCode\n${await launch.readAsString()}\n');

      expect(await update(), isUpdate(http: true, longpolling: true));
      expect(await devConf.readAsString(), newPorts);
      expect(await rootConf.readAsString(), ports);
    });
  });

  group('port longpolling trong launch.json', () {
    for (final (args, http, longpolling) in [
      (['--gevent-port=9072'], null, 9072),
      (['--gevent-port', '9072'], null, 9072),
      (['--longpolling-port=9072'], null, 9072),
      (['--longpolling-port', '9072'], null, 9072),
      (['--gevent-port'], null, null),
      (['--gevent-port=abc'], null, null),
      (['--http-port=9000', '--gevent-port=9072'], 9000, 9072),
    ]) {
      test('$args → $http / $longpolling, vẫn sửa conf', () async {
        await rootConf.writeAsString(ports);
        await writeLaunch(['-c', 'odoo.conf', ...args]);

        expect(
            await update(),
            isUpdate(
                http: true,
                longpolling: true,
                launchHttpPort: http,
                launchLongpollingPort: longpolling));
        expect(await rootConf.readAsString(), newPorts);
      });
    }
  });

  group('--http-port trong launch.json', () {
    for (final (args, expected) in [
      (['--http-port=9000'], 9000),
      (['--http-port', '9000'], 9000),
      (['-p', '9000'], 9000),
      (['--dev', 'xml'], null),
      (['--http-port'], null),
      (['--http-port=abc'], null),
    ]) {
      test('$args → launchHttpPort $expected, vẫn sửa conf', () async {
        await rootConf.writeAsString(ports);
        await writeLaunch(['-c', 'odoo.conf', ...args]);

        expect(
            await update(),
            isUpdate(
                http: true, longpolling: true, launchHttpPort: expected));
        expect(await rootConf.readAsString(), newPorts);
      });
    }
  });

  group('nội dung', () {
    for (final (name, before, after, http, longpolling) in [
      (
        'dòng comment ; và # đứng trước → chỉ sửa dòng thật',
        ';http_port = 1111\n# http_port = 2222\n  ; http_port = 3333\n'
            '#longpolling_port = 4444\n; gevent_port = 5555\n$ports',
        ';http_port = 1111\n# http_port = 2222\n  ; http_port = 3333\n'
            '#longpolling_port = 4444\n; gevent_port = 5555\n$newPorts',
        true,
        true,
      ),
      (
        'chỉ có dòng comment → không sửa, báo không tìm thấy',
        ';http_port = 8069\n# longpolling_port = 8072\n',
        ';http_port = 8069\n# longpolling_port = 8072\n',
        false,
        false,
      ),
      (
        'key có tiền tố/hậu tố và key khác → không đụng',
        'proxy_http_port = 1\nxmlrpc_port = 2\nxmlrpcs_port = 3\n'
            'http_port_extra = 4\nmy_gevent_port = 5\nx_longpolling_port = 6\n',
        'proxy_http_port = 1\nxmlrpc_port = 2\nxmlrpcs_port = 3\n'
            'http_port_extra = 4\nmy_gevent_port = 5\nx_longpolling_port = 6\n',
        false,
        false,
      ),
      (
        'có cả longpolling_port lẫn gevent_port → sửa cả hai',
        'http_port = 8069\nlongpolling_port = 8072\ngevent_port = 8072\n',
        'http_port = 8169\nlongpolling_port = 8172\ngevent_port = 8172\n',
        true,
        true,
      ),
      (
        'giữ nguyên khoảng trắng, CRLF và phần còn lại',
        '[options]\r\nhttp_port=8069\r\n\tgevent_port   =\t8072 \r\n'
            'db_port = 8069\r\n\r\nworkers = 2',
        '[options]\r\nhttp_port=8169\r\n\tgevent_port   =\t8172 \r\n'
            'db_port = 8069\r\n\r\nworkers = 2',
        true,
        true,
      ),
      (
        'dùng dấu : thay cho = → vẫn sửa, giữ dấu :',
        'http_port: 8069\ngevent_port : 8072\n',
        'http_port: 8169\ngevent_port : 8172\n',
        true,
        true,
      ),
      (
        'key viết hoa → vẫn sửa, giữ chữ hoa',
        'HTTP_PORT = 8069\nLongpolling_Port = 8072\n',
        'HTTP_PORT = 8169\nLongpolling_Port = 8172\n',
        true,
        true,
      ),
      (
        'thiếu dòng longpolling → vẫn sửa http_port',
        'http_port = 8069\n',
        'http_port = 8169\n',
        true,
        false,
      ),
      (
        'thiếu dòng http_port → vẫn sửa longpolling',
        'gevent_port = 8072\n',
        'gevent_port = 8172\n',
        false,
        true,
      ),
      (
        'key có nhưng giá trị trống → không nuốt sang dòng sau',
        'http_port =\n8069\nlongpolling_port = 8072\n',
        'http_port =\n8069\nlongpolling_port = 8172\n',
        false,
        true,
      ),
    ]) {
      test(name, () async {
        await rootConf.writeAsString(before);

        expect(
            await update(), isUpdate(http: http, longpolling: longpolling));
        expect(await rootConf.readAsString(), after);
      });
    }

    for (final (name, content) in [
      ('port đã đúng', newPorts),
      ('không có dòng port', '[options]\nworkers = 2\n'),
    ]) {
      test('$name → không ghi lại file', () async {
        await rootConf.writeAsString(content);
        final old = DateTime(2020);
        await rootConf.setLastModified(old);

        await update();

        expect(await rootConf.lastModified(), old);
      });
    }
  });
}
