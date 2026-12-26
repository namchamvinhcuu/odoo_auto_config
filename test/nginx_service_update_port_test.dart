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
            _ when path == conf.path => path,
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

  test('hand-written conf → every other byte is kept', () async {
    // `@` đánh dấu những chỗ được phép đổi. Có CRLF, tab, khoảng trắng cuối dòng,
    // tiếng Việt, và không có xuống dòng ở cuối file.
    const template = '# Ứng dụng của tôi: proxy_pass http://127.0.0.1:3000;\r\n'
        'upstream app {\n'
        '    server app:@ weight=2;  \n'
        '\tserver   127.0.0.1:@;\n'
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
        '\t\tproxy_pass   https://api.local:@/v1/3000/;  # cũ: server a:3000\n'
        '        # proxy_pass http://127.0.0.1:3000;\n'
        '    }\n'
        '    location /ws { proxy_pass http://127.0.0.1:@; }\r\n'
        '}';

    await expectUpdated(template.replaceAll('@', '3000'),
        template.replaceAll('@', '3111'));
  });

  test('several ports → only the old one is replaced', () async {
    String several(int port) => 'location / { proxy_pass http://a:$port; }\n'
        'location /b { proxy_pass http://a:30001; }\n'
        'location /c { proxy_pass http://a:4000; }\n';

    await expectUpdated(several(3000), several(3111));
  });

  for (final from in [null, 9999]) {
    test('old port $from is not in the conf, one target → it is replaced',
        () async {
      String targets(int port) => 'upstream a {\n  server h1:$port;\n'
          '  server h2:$port;\n}\n';

      await expectUpdated(targets(5000), targets(3111), from: from);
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
          'upstream a { server [::1]:@; }\n',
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
