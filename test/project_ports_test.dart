// `ProjectPorts`: port mà Odoo và nginx thật sự dùng, so với port của project.
// Trước đây một lần cập nhật dở dang bị quên khi đóng dialog, và nginx bị trỏ sang
// port mà Odoo không dùng.
//
// Chỉ đọc file, trong thư mục tạm; mọi path khác bị chặn, xem
// `support/redirect_config_io.dart`.

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/models/project_info.dart';
import 'package:odoo_auto_config/services/project_ports.dart';
import 'package:odoo_auto_config/services/storage_service.dart';
import 'package:odoo_auto_config/templates/nginx_templates.dart';
import 'package:path/path.dart' as p;

import 'support/redirect_config_io.dart';

void main() {
  late Directory temp;
  late String projectPath;
  late File odooConf;
  late File nginxConf;

  /// Các dòng app đã ghi log. Path lạ hay lỗi khi đọc đều để lại một dòng.
  late List<String> logs;

  /// Settings nginx trong config.
  void writeSettings(Map<String, Object?>? nginx) =>
      File(p.join(temp.path, configFileName)).writeAsStringSync(jsonEncode({
        'settings': {'nginx': ?nginx},
      }));

  void writeLaunch(List<String> args) =>
      (File(p.join(projectPath, '.vscode', 'launch.json'))
            ..createSync(recursive: true))
          .writeAsStringSync(jsonEncode({
        'configurations': [
          {'program': 'odoo-bin', 'args': args},
        ],
      }));

  String site(int http, int longpolling) => NginxTemplates.odooConf(
      domain: 'demo.x.test', httpPort: http, longpollingPort: longpolling);

  setUp(() async {
    logs = [];
    final created = await Directory.systemTemp.createTemp('oac_ports_');
    temp = Directory(await created.resolveSymbolicLinks());
    addTearDown(() => temp.delete(recursive: true));
    projectPath = p.join(temp.path, 'demo');
    Directory(projectPath).createSync();
    Directory(p.join(temp.path, 'conf.d')).createSync();
    odooConf = File(p.join(projectPath, 'odoo.conf'))
      ..writeAsStringSync('http_port = 8169\nlongpolling_port = 8172\n');
    nginxConf = File(p.join(temp.path, 'conf.d', 'demo.conf'))
      ..writeAsStringSync(site(8169, 8172));
    writeSettings({
      'confDir': p.join(temp.path, 'conf.d'),
      'domainSuffix': '.x.test',
    });
    addTearDown(StorageService.resetUnreadableConfig);
  });

  ProjectInfo project({String? nginx = 'demo'}) => ProjectInfo(
        name: 'demo',
        path: projectPath,
        description: '',
        httpPort: 8169,
        longpollingPort: 8172,
        createdAt: '2026-01-01',
        nginxSubdomain: nginx,
      );

  Future<T> redirected<T>(Future<T> Function() body) {
    final io = RedirectConfigIO(temp.path)..checkRedirected();
    final original = debugPrint;
    addTearDown(() => debugPrint = original);
    debugPrint = (message, {wrapWidth}) => logs.add(message ?? '');
    return IOOverrides.runWithIOOverrides(body, io);
  }

  Future<List<String>> mismatches({String? nginx = 'demo'}) async => [
        for (final m in await redirected(
            () => ProjectPorts.mismatches(project(nginx: nginx))))
          '${m.place}: ${m.ports}',
      ];

  group('mismatches', () {
    test('mọi nơi đúng port → không có gì', () async {
      expect(await mismatches(), isEmpty);
    });

    test('nginx cùng port cũ với Odoo → chỉ nêu Odoo, xét riêng từng port',
        () async {
      odooConf.writeAsStringSync('http_port = 8069\ngevent_port = 8072\n');
      nginxConf.writeAsStringSync(site(8069, 8072));
      expect(await mismatches(), ['Odoo: HTTP 8069, longpolling 8072']);

      nginxConf.writeAsStringSync(site(8069, 9072));
      expect(await mismatches(),
          ['Odoo: HTTP 8069, longpolling 8072', 'Nginx: longpolling 9072']);
    });

    test('không biết port của Odoo → nêu nginx', () async {
      odooConf.writeAsStringSync('longpolling_port = 8072\n');
      nginxConf.writeAsStringSync(site(8069, 8072));

      expect(await mismatches(), ['Odoo: longpolling 8072', 'Nginx: HTTP 8069']);
    });

    test('chỉ nêu port bị lệch', () async {
      odooConf.writeAsStringSync('http_port = 8069\nlongpolling_port = 8172\n');
      nginxConf.writeAsStringSync(site(8169, 8072));

      expect(await mismatches(), ['Odoo: HTTP 8069', 'Nginx: longpolling 8072']);
    });

    test('project không có nginx → không xét conf cùng tên', () async {
      nginxConf.writeAsStringSync(site(8069, 8072));

      expect(await mismatches(nginx: null), isEmpty);
      expect(logs, isEmpty);
      expect(await mismatches(), isNotEmpty);
    });

    for (final (name, settings) in [
      ('confDir trống', {'confDir': '', 'domainSuffix': '.x.test'}),
      ('không có settings nginx', null),
    ]) {
      test('$name → vẫn xét Odoo, không tìm conf của nginx', () async {
        writeSettings(settings);
        odooConf.writeAsStringSync('http_port = 8069\n');

        expect(await mismatches(), ['Odoo: HTTP 8069']);
        expect(logs, isEmpty);
      });
    }

    for (final (name, arrange) in <(String, void Function())>[
      (
        'launch.json chỉ định conf không tồn tại',
        () => writeLaunch(['-c', 'missing.conf']),
      ),
      ('odoo.conf không đọc được', () => odooConf.writeAsBytesSync([0xff])),
      ('không có odoo.conf', () => odooConf.deleteSync()),
      (
        'odoo.conf không có dòng port',
        () => odooConf.writeAsStringSync('[options]\n;http_port = 8069\n'),
      ),
    ]) {
      test('$name → không coi là lệch, vẫn xét nginx', () async {
        arrange();
        expect(await mismatches(), isEmpty);

        nginxConf.writeAsStringSync(site(8069, 8172));
        expect(await mismatches(), ['Nginx: HTTP 8069']);
      });
    }

    for (final (name, arrange) in <(String, void Function())>[
      ('không đọc được', () => nginxConf.writeAsBytesSync([0xff])),
      ('không tồn tại', () => nginxConf.deleteSync()),
      (
        'có port không rõ ràng',
        () => nginxConf.writeAsStringSync('location / {\n'
            '  proxy_pass http://127.0.0.1:8069;\n'
            '  proxy_pass http://127.0.0.1:8070;\n}\n'),
      ),
    ]) {
      test('nginx conf $name → không coi là lệch, vẫn xét Odoo', () async {
        arrange();
        expect(await mismatches(), isEmpty);

        odooConf.writeAsStringSync('http_port = 8069\n');
        expect(await mismatches(), ['Odoo: HTTP 8069']);
      });
    }

    test('port trong launch.json thắng odoo.conf', () async {
      writeLaunch(['-c', 'odoo.conf', '--http-port', '9000']);
      expect(await mismatches(), ['Odoo: HTTP 9000']);

      // Conf ở port cũ, nhưng server không dùng nó.
      odooConf.writeAsStringSync('http_port = 8069\nlongpolling_port = 8172\n');
      writeLaunch(['-c', 'odoo.conf', '--http-port', '8169']);
      expect(await mismatches(), isEmpty);
    });
  });

  // Các trường hợp thường (cả hai port được nhận, chỉ một, không port nào) đi
  // qua dialog thật trong `project_info_port_mismatch_test.dart`.
  group('forNginx', () {
    const both = (http: true, longpolling: true);
    const onlyHttp = (http: true, longpolling: false);
    const onlyLp = (http: false, longpolling: true);

    Future<({int http, int longpolling})?> forNginx({
      required ({bool http, bool longpolling}) taken,
      required ({bool http, bool longpolling}) changed,
    }) =>
        redirected(() =>
            ProjectPorts.forNginx(project(), taken: taken, changed: changed));

    String location(String path, List<int> ports) => [
          'location $path {',
          for (final port in ports) '  proxy_pass http://127.0.0.1:$port;',
          '}\n',
        ].join('\n');

    final unclearHttp =
        location('/', [8069, 8070]) + location('/longpolling/', [8072]);
    final unclearLp =
        location('/', [8069]) + location('/longpolling/', [8072, 8073]);
    for (final (name, taken) in [
      ('HTTP', onlyLp),
      ('longpolling', onlyHttp),
    ]) {
      test('nginx không có file conf, $name bị từ chối → không tạo conf khi port '
          'đó vừa đổi', () async {
        nginxConf.deleteSync();

        expect(await forNginx(taken: taken, changed: both), isNull);
        // Port bị từ chối mà không đổi thì vẫn là port của project.
        expect(await forNginx(taken: taken, changed: taken),
            (http: 8169, longpolling: 8172));
        expect(logs, isEmpty);
      });
    }

    // Conf có đó thì `NginxConf.withOdooPorts` quyết định: bỏ qua longpolling khi
    // không có khối nào của nó, và từ chối, có báo cho user, khi port không rõ.
    for (final (name, conf, taken) in [
      ('có HTTP port không rõ ràng', unclearHttp, onlyLp),
      ('có longpolling không rõ ràng', unclearLp, onlyHttp),
      ('không có khối longpolling', location('/', [8069]), onlyHttp),
    ]) {
      test('nginx conf $name, port đó bị từ chối → port của project',
          () async {
        nginxConf.writeAsStringSync(conf);

        for (final changed in [both, taken]) {
          expect(await forNginx(taken: taken, changed: changed),
              (http: 8169, longpolling: 8172));
        }
        expect(logs, isEmpty);
      });
    }

    test('chỉ port được nhận không rõ ràng trong nginx → vẫn đổi nó, giữ port '
        'kia', () async {
      nginxConf.writeAsStringSync(unclearHttp);
      expect(await forNginx(taken: onlyHttp, changed: both),
          (http: 8169, longpolling: 8072));

      nginxConf.writeAsStringSync(unclearLp);
      expect(await forNginx(taken: onlyLp, changed: both),
          (http: 8069, longpolling: 8172));
    });

    test('port bị từ chối và không đổi → giữ port đang có trong nginx',
        () async {
      nginxConf.writeAsStringSync(site(8069, 8072));

      expect(await forNginx(taken: onlyHttp, changed: onlyHttp),
          (http: 8169, longpolling: 8072));
      expect(await forNginx(taken: onlyLp, changed: onlyLp),
          (http: 8069, longpolling: 8172));
    });

    test('nginx conf không đọc được → null và có log, không ném lỗi; không cần '
        'đọc thì vẫn trả về port của project', () async {
      nginxConf.writeAsBytesSync([0xff]);

      expect(await forNginx(taken: onlyHttp, changed: onlyHttp), isNull);
      expect(logs, [
        allOf(startsWith('[ProjectPorts] nginx ports of $projectPath: '),
            contains(nginxConf.path)),
      ]);

      expect(await forNginx(taken: both, changed: both),
          (http: 8169, longpolling: 8172));
      expect(logs, hasLength(1));
    });
  });
}
