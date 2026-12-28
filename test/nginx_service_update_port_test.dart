// `NginxService.updateGenericPort`: đổi port của project trong mục Other Projects
// thì sửa đúng port trong nginx conf đang có. Conf có thể do người dùng tự viết,
// nên mọi byte khác phải giữ nguyên, và khi không rõ phải thay port nào thì
// không sửa gì.
//
// ── An toàn ──
// `NginxService.runCommand` luôn là bản giả, nên không có container nào bị
// reload. `IOOverrides` chuyển config và conf vào thư mục tạm; `File` khác ném lỗi.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/models/command_result.dart';
import 'package:odoo_auto_config/services/nginx_service.dart';
import 'package:odoo_auto_config/templates/nginx_templates.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory tmp;
  late File conf;
  late CommandResult reloadResult;
  late List<String> commands;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('nginx_update_port_test_');
    addTearDown(() => tmp.delete(recursive: true));
    conf = File(p.join(tmp.path, 'my_app.conf'));
    await File(p.join(tmp.path, 'fake_config.json')).writeAsString(jsonEncode({
      'settings': {
        'nginx': {
          'confDir': tmp.path,
          'domainSuffix': '.x.test',
          'containerName': 'nginx-test',
        },
      },
    }));
    reloadResult = const CommandResult(exitCode: 0, stdout: '', stderr: '');
    commands = [];
    final original = NginxService.runCommand;
    addTearDown(() => NginxService.runCommand = original);
    NginxService.runCommand = (executable, args) async {
      commands.add(args.join(' '));
      return reloadResult;
    };
  });

  Future<String?> update({int? from = 3000, int to = 3111}) =>
      IOOverrides.runZoned(
        () => NginxService.updateGenericPort(
            subdomain: 'my-app', oldPort: from, newPort: to),
        createFile: (path) {
          final target = switch (p.basename(path)) {
            'odoo_auto_config.json' => p.join(tmp.path, 'fake_config.json'),
            'docker' => p.join(tmp.path, 'khong_co_docker'),
            // App tìm conf theo đúng tên subdomain trước.
            _ when path == conf.path || path == p.join(tmp.path, 'my-app.conf') =>
              path,
            _ => throw StateError('File bị chặn trong test: $path'),
          };
          return Zone.root.run(() => File(target));
        },
      );

  Future<void> expectUpdated(String before, String after,
      {int? from = 3000}) async {
    await conf.writeAsString(before);

    expect(await update(from: from), isNull);

    expect(await conf.readAsBytes(), utf8.encode(after));
    expect(commands, ['exec nginx-test nginx -s reload']);
  }

  for (final hostNetwork in [true, false]) {
    test('generated conf (host network: $hostNetwork) → only the port changes',
        () async {
      String generated(int port) => NginxTemplates.genericConf(
          domain: 'my-app.x.test', port: port, useHostNetwork: hostNetwork);

      await expectUpdated(generated(3000), generated(3111));
    });
  }

  /// [port] chỉ nằm ở những chỗ được phép đổi. Có CRLF, tab, khoảng trắng cuối
  /// dòng, tiếng Việt, và không có xuống dòng ở cuối file.
  String handWritten(int port,
          {String app = 'localhost', String api = 'host.docker.internal'}) =>
      '# Ứng dụng của tôi: proxy_pass http://127.0.0.1:3000;\r\n'
      'upstream app {\n'
      '    server $app:$port weight=2;  \n'
      '\tserver   127.0.0.1:$port;\n'
      '    #server backup:3000;\n'
      '}\n'
      'server {\n'
      '    listen 3000 ssl;\n'
      '    listen 0.0.0.0:3000;\n'
      '    server_name my-app.x.test host:3000;\n'
      '    return 301 https://\$host:\$server_port\$request_uri;\n'
      '    proxy_set_header X-Forwarded-Port \$server_port;\n'
      '    location / { proxy_pass http://app; }\n'
      '    location /api/ {\n'
      '\t\tproxy_pass   https://$api:$port/v1/3000/;  # cũ: server a:3000\n'
      '        # proxy_pass http://127.0.0.1:3000;\n'
      '    }\n'
      '    location /ws { proxy_pass http://0.0.0.0:$port; }\r\n'
      '}';

  test('hand-written conf → every other byte is kept', () async {
    await expectUpdated(handWritten(3000), handWritten(3111));
  });

  test('several ports → only the old one is replaced', () async {
    String several(int port) => 'location / { proxy_pass http://a:$port; }\n'
        'location /b { proxy_pass http://a:30001; }\n'
        'location /c { proxy_pass http://a:4000; }\n';

    await expectUpdated(several(3000), several(3111));
  });

  String generatedOdoo(int http, int lp) => NginxTemplates.odooConf(
      domain: 'my-app.x.test', httpPort: http, longpollingPort: lp);

  for (final from in [null, 9999]) {
    for (final hostNetwork in [true, false]) {
      test(
          'generated conf (host network: $hostNetwork), old port $from is not '
          'in it → the new template', () async {
        String generated(int port) => NginxTemplates.genericConf(
            domain: 'my-app.x.test', port: port, useHostNetwork: hostNetwork);

        await expectUpdated(generated(5000), generated(3111), from: from);
      });
    }

    test(
        'generated Odoo conf with equal ports, old port $from is not in it → '
        'the new template', () async {
      await expectUpdated(generatedOdoo(5000, 5000), generatedOdoo(3111, 3111),
          from: from);
    });
  }

  // Regression test cho bug: chỉ thấy đích cuối cùng trên mỗi dòng nên sửa nhầm
  // port, và không thấy host IPv6 trong ngoặc vuông. `@` là chỗ được phép đổi.
  for (final (name, template) in [
    (
      'one-line upstream, another port last',
      'upstream a { server h:@; server h:4000; }\n',
    ),
    (
      'one-line locations, the old port twice',
      'location / { proxy_pass http://h:@; } '
          'location /b { proxy_pass http://h:@; }\n',
    ),
    (
      'IPv6 host',
      'location / { proxy_pass http://[2001:4860::8888]:@; }\n'
          'upstream a { server [2001:4860::8888]:@; }\n',
    ),
    (
      'IPv6 and IPv4 names of this machine',
      'location / { proxy_pass http://[::1]:@; }\n'
          'upstream a { server 127.0.0.1:@; }\n',
    ),
    (
      'headers with the old port',
      'add_header Access-Control-Allow-Origin "http://localhost:3000";\n'
          'location / { proxy_set_header Host \$host:3000; proxy_pass http://h:@; }\n',
    ),
    (
      'targets after # on the same line',
      'server h:@; server h:@; # server h:3000; proxy_pass http://h:3000;\n',
    ),
  ]) {
    test('$name → only the old port outside comments changes', () async {
      await expectUpdated(template.replaceAll('@', '3000'),
          template.replaceAll('@', '3111'));
    });
  }

  for (final (name, content, from, found) in [
    (
      'several ports on one line, none is the old one',
      'upstream a { server h:4000; server h:5000; }\n',
      3000,
      '4000, 5000',
    ),
    (
      'several ports, none is the old one',
      'proxy_pass http://a:4000;\nproxy_pass http://a:5000;\n',
      3000,
      '4000, 5000',
    ),
    (
      'several ports, old port unknown',
      'proxy_pass http://a:4000;\nproxy_pass http://a:5000;\n',
      null,
      '4000, 5000',
    ),
    (
      'no port at all',
      'listen 3000;\nproxy_pass http://\$app;\n# proxy_pass http://a:3000;\n',
      3000,
      'none',
    ),
    for (final (where, block) in [
      ('in a variable', 'set \$u http://127.0.0.1:3000; proxy_pass \$u;'),
      ('in quotes', 'proxy_pass "http://127.0.0.1:3000";'),
    ]) ...[
      (
        'the old port readable, and also $where',
        'location / { proxy_pass http://127.0.0.1:3000; }\n'
            'location /b { $block }\n',
        3000,
        '3000',
      ),
      (
        // Port 4000 là của app khác, dù là port duy nhất đọc được.
        'the old port only $where, next to another target',
        'location / { $block }\n'
            'location /api { proxy_pass http://127.0.0.1:4000; }\n',
        3000,
        '4000',
      ),
    ],
    // Một port trên nhiều máy: chỉ một máy là của project, và không rõ là máy nào.
    (
      'hand-written conf, the old port on several machines',
      handWritten(3000, app: 'app', api: 'api.local'),
      3000,
      '3000',
    ),
    for (final from in [null, 9999])
      (
        'old port $from is not in the conf, one port on two machines',
        'upstream a {\n  server h1:5000;\n  server h2:5000;\n}\n',
        from,
        '5000',
      ),
    for (final from in [null, 9999])
      (
        'generated Odoo conf with two ports, old port $from is not in it',
        generatedOdoo(8069, 8072),
        from,
        '8069, 8072',
      ),
    // Conf tự viết: đích duy nhất vẫn có thể là của app khác.
    for (final from in [null, 9999]) ...[
      (
        'old port $from is not in the conf, one target',
        'upstream a {\n  server localhost:5000;\n  server 127.0.0.1:5000;\n}\n'
            'location / { proxy_pass http://a; }\n',
        from,
        '5000',
      ),
      (
        'old port $from is not in the conf, and no proxy_pass uses the upstream',
        'upstream a {\n  server localhost:5000;\n  server 127.0.0.1:5000;\n}\n',
        from,
        '5000',
      ),
    ],
    // Đích của `/` không đọc được, nên port 4000 của /api có thể là của app khác.
    for (final (where, block) in [
      ('in a variable', 'set \$u http://127.0.0.1:3005; proxy_pass \$u;'),
      ('in quotes', 'proxy_pass "http://127.0.0.1:3005";'),
      ('in a variable of another file', 'proxy_pass \$app;'),
    ])
      for (final from in [3000, null, 3005])
        (
          'the target of / is $where, old port $from, /api is readable',
          'location / { $block }\n'
              'location /api { proxy_pass http://127.0.0.1:4000; }\n',
          from,
          '4000',
        ),
    for (final block in ['fastcgi_pass 127.0.0.1:9000;', 'include app.inc;'])
      for (final from in [9000, null])
        (
          '/ has only $block old port $from, /api is readable',
          'location / { $block }\n'
              'location /api { proxy_pass http://127.0.0.1:4000; }\n',
          from,
          '4000',
        ),
    (
      'one port on an IPv6 host and on this machine',
      'location / { proxy_pass http://[2001:4860::8888]:3000; }\n'
          'upstream a { server [::1]:3000; }\n',
      3000,
      '3000',
    ),
  ]) {
    test('$name → throws and changes nothing', () async {
      await conf.writeAsString(content);

      await expectLater(
          update(from: from),
          throwsA(isA<Exception>().having((e) => '$e', 'message',
              allOf(contains('my_app.conf'), contains('(found: $found)')))));

      expect(await conf.readAsString(), content);
      expect(commands, isEmpty);
    });
  }

  test('no conf file → throws and creates nothing', () async {
    await expectLater(update(), throwsA(isA<FileSystemException>()));

    expect(await conf.exists(), isFalse);
    expect(commands, isEmpty);
  });

  test('reload fails → warning, the conf is already updated', () async {
    reloadResult = const CommandResult(
        exitCode: 1, stdout: '', stderr: 'container is not running');
    await conf.writeAsString('proxy_pass http://a:3000;\n');

    expect(await update(), 'nginx reload: container is not running');
    expect(await conf.readAsString(), 'proxy_pass http://a:3111;\n');
  });
}
