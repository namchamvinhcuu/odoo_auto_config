// `NginxConf`: đọc và sửa nội dung một conf có thể do người dùng tự viết. Chỉ là
// xử lý chuỗi, nên không có file hay lệnh nào.

import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/services/nginx_conf.dart';
import 'package:odoo_auto_config/templates/nginx_templates.dart';

void main() {
  /// `@H` và `@L` là những chỗ được phép đổi.
  String at(String template, int http, int lp) =>
      template.replaceAll('@H', '$http').replaceAll('@L', '$lp');

  String? change(String conf, int http, int lp) =>
      NginxConf.withOdooPorts(conf, httpPort: http, longpollingPort: lp);

  group('hand-written, both ports are clear → only they change:', () {
    for (final (name, template) in [
      (
        'named upstreams',
        'upstream odoo {\r\n'
            '    server 127.0.0.1:@H weight=1 fail_timeout=0;\r\n'
            '}\r\n'
            'upstream odoochat { server 127.0.0.1:@L; }  # was 8072\n'
            'upstream files { server 127.0.0.1:9000; }\n'
            'server {\n'
            '\tlisten 8069;\n'
            '\tlocation /longpolling { proxy_pass http://odoochat; }\n'
            '\tlocation / { proxy_pass http://odoo; }\n'
            '\tlocation /files { proxy_pass http://files; }\n'
            '}',
      ),
      (
        'named upstream with two names of this machine on the same port',
        'upstream odoo { server localhost:@H; server 127.0.0.1:@H backup; }\n'
            'location / { proxy_pass http://odoo/; }\n'
            'location /longpolling/ { proxy_pass http://a:@L; }\n',
      ),
      (
        '/websocket straight to the longpolling port',
        'location /websocket { proxy_pass http://127.0.0.1:@L; }\n'
            'location / { proxy_pass http://127.0.0.1:@H; }\n'
            'location /static { proxy_pass http://127.0.0.1:9000; }\n',
      ),
      (
        'a block for /longpolling wins over /websocket',
        'location /websocket { proxy_pass http://127.0.0.1:9000; }\n'
            'location /longpolling { proxy_pass http://127.0.0.1:@L; }\n'
            'location / { proxy_pass http://127.0.0.1:@H; }\n',
      ),
      (
        'if {} before proxy_pass',
        'location / {\n'
            '    if (\$request_method = TRACE) { return 405; }\n'
            '    if (\$host = old.x.test) {\n'
            '        return 301 https://my-app.x.test/#/8069;\n'
            '    }\n'
            '    proxy_pass http://127.0.0.1:@H;\n'
            '}\n'
            'location /longpolling/ {\n'
            '    if (\$x) { set \$y 80720; }\n'
            '    proxy_pass http://127.0.0.1:@L;\n'
            '}\n',
      ),
      (
        'nested location without a target of its own',
        'location / {\n'
            '    location ~ \\.(css|js)\$ { expires 30d; }\n'
            '    proxy_pass http://127.0.0.1:@H;\n'
            '}\n'
            'location /longpolling/ { proxy_pass http://127.0.0.1:@L; }\n',
      ),
      (
        'nested location in a block that is not Odoo',
        'location /files {\n'
            '    location /files/a { proxy_pass http://127.0.0.1:9001; }\n'
            '    proxy_pass http://127.0.0.1:9000;\n'
            '}\n'
            'location / { proxy_pass http://127.0.0.1:@H; }\n'
            'location /longpolling/ { proxy_pass http://127.0.0.1:@L; }\n',
      ),
      (
        'braces in a comment',
        'location / { # } the end? {\n'
            '    proxy_pass http://127.0.0.1:@H;\n'
            '}\n'
            'location /longpolling/ { proxy_pass http://127.0.0.1:@L; }\n',
      ),
      for (final path in [
        '^~ /longpolling/',
        '~* /longpolling',
        '~ ^/(websocket|longpolling)',
      ])
        (
          'location $path',
          'location / { proxy_pass http://127.0.0.1:@H; }\n'
              'location $path { proxy_pass http://127.0.0.1:@L; }\n',
        ),
      (
        'upstreams with keepalive and server parameters',
        'upstream odoo { server h:@H weight=2; keepalive 16; }\n'
            'upstream chat { server h:@L weight=2 max_fails=0; keepalive 16; }\n'
            'location / { proxy_pass http://odoo; }\n'
            'location /longpolling/ { proxy_pass http://chat; }\n',
      ),
      (
        'include next to proxy_pass',
        'location / { include proxy_params; proxy_pass http://h:@H; }\n'
            'location /longpolling/ { include proxy_params; proxy_pass http://h:@L; }\n',
      ),
      for (final tail in [r'$request_uri', '?x'])
        (
          '$tail right after the ports',
          'location / { proxy_pass http://h:@H$tail; }\n'
              'location /longpolling/ { proxy_pass http://h:@L$tail; }\n',
        ),
      (
        'a regular expression for /websocket alone',
        'location / { proxy_pass http://h:@H; }\n'
            'location ~* ^/websocket { proxy_pass http://h:@L; }\n',
      ),
      (
        'another app at /chat/websocket/ with its target in a variable',
        'location / { proxy_pass http://h:@H; }\n'
            'location /longpolling/ { proxy_pass http://h:@L; }\n'
            'location /chat/websocket/ { proxy_pass \$chat; }\n',
      ),
      (
        'listen and server_name with the old ports',
        'listen 8069;\nlisten 127.0.0.1:8072;\nserver_name my-app:8069 8072.x.test;\n'
            'location / { proxy_pass http://127.0.0.1:@H; }\n'
            'location /longpolling/ { proxy_pass http://127.0.0.1:@L; }\n',
      ),
    ]) {
      test(name, () {
        final conf = at(template, 8069, 8072);

        expect(NginxConf.odooPorts(conf), (httpPort: 8069, lpPort: 8072));
        expect(change(conf, 8169, 8172), at(template, 8169, 8172));
        expect(change(conf, 8072, 8069), at(template, 8072, 8069));
        expect(NginxConf.isGenerated(conf), isFalse);
      });
    }
  });

  group('hand-written, the port is unclear → refused:', () {
    const lp = 'location /longpolling/ { proxy_pass http://127.0.0.1:8072; }\n';
    for (final (name, conf) in [
      (
        'load-balanced upstream',
        'upstream odoo { server 127.0.0.1:8069; server 127.0.0.1:8079; }\n'
            'location / { proxy_pass http://odoo; }\n',
      ),
      (
        'if {} with a proxy_pass of its own',
        'location / {\n'
            '    if (\$cookie_beta) { proxy_pass http://127.0.0.1:9000; }\n'
            '    proxy_pass http://127.0.0.1:8069;\n'
            '}\n',
      ),
      (
        'nested location with another target',
        'location / {\n'
            '    location /api { proxy_pass http://127.0.0.1:9000; }\n'
            '    proxy_pass http://127.0.0.1:8069;\n'
            '}\n',
      ),
      (
        '/ redirects to /#/app, and the next location has a target',
        'location / { return 302 /#/app; }\n'
            'location /web { proxy_pass http://127.0.0.1:3000; }\n',
      ),
      (
        'if {} with a readable port, then an upstream that is not in this file',
        'location / {\n'
            '    if (\$x) { proxy_pass http://h:9000; }\n'
            '    proxy_pass http://odoo;\n'
            '}\n',
      ),
      (
        'if {} with a variable, then a readable port',
        'location / {\n'
            '    if (\$x) { proxy_pass \$beta; }\n'
            '    proxy_pass http://127.0.0.1:8069;\n'
            '}\n',
      ),
    ]) {
      test(name, () {
        expect(
            NginxConf.odooPorts('$conf$lp'), (httpPort: null, lpPort: 8072));
        expect(change('$conf$lp', 8169, 8172), isNull);
      });
    }

    // Port của `/` thì rõ. Sửa mỗi nó là mới sửa một nửa mà đã báo xong.
    const http = 'location / { proxy_pass http://127.0.0.1:8069; }\n';
    for (final (name, conf) in [
      (
        // Không còn port nào khác port cũ của / và port longpolling mới.
        '/longpolling/ names two ports',
        'upstream chat { server 127.0.0.1:8069; server 127.0.0.1:8172; }\n'
            'location /longpolling/ { proxy_pass http://chat; }\n',
      ),
      (
        '/longpolling/ leads to an upstream that is not in this file',
        'location /longpolling/ { proxy_pass http://chat; }\n',
      ),
      (
        '/longpolling/ leads to an upstream whose servers are in another file',
        'upstream chat { include /etc/nginx/chat.inc; }\n'
            'location /longpolling/ { proxy_pass http://chat; }\n',
      ),
      (
        '/longpolling/ has its port in a variable',
        'location /longpolling/ {\n'
            '    set \$lp 8072;\n'
            '    proxy_pass http://127.0.0.1:\$lp;\n'
            '}\n',
      ),
      (
        '/longpolling/ has a quoted address',
        'location /longpolling/ { proxy_pass "http://127.0.0.1:8072"; }\n',
      ),
      for (final path in ['^~ /longpolling/', '~* /longpolling'])
        (
          '$path leads to an upstream that is not in this file',
          'location $path { proxy_pass http://chat; }\n',
        ),
      for (final (name, servers) in [
        ('without a port', 'server chat.internal;'),
        ('with and without a port', 'server a:8072; server b;'),
        ('on a unix: socket', 'server unix:/run/chat.sock;'),
        ('with a port, and more in another file', 'server a:8072; include more.inc;'),
      ])
        (
          '/longpolling/ leads to an upstream $name',
          'upstream chat { $servers }\n'
              'location /longpolling/ { proxy_pass http://chat; }\n',
        ),
      (
        '/longpolling/ leads to a unix: socket',
        'location /longpolling/ { proxy_pass http://unix:/run/chat.sock; }\n',
      ),
      (
        '/longpolling/ has its target in another file',
        'location /longpolling/ { include /etc/nginx/chat.inc; }\n',
      ),
      (
        '/websocket has an unreadable target, /longpolling/ a readable one',
        'location /websocket { proxy_pass \$chat; }\n$lp',
      ),
      // Port 9000 là của app khác, không phải port longpolling của project.
      for (final path in [
        '/chat/websocket/',
        '/websocket-demo/',
        '/docs/longpolling/',
      ])
        (
          'no longpolling block, and another app at $path',
          'location $path { proxy_pass http://127.0.0.1:9000; }\n',
        ),
      for (final path in [
        r'~ ^/(?:websocket|longpolling)',
        r'~ ^\/longpolling',
        '"/longpolling/"',
      ])
        (
          'location $path has its target in a variable',
          'location $path {\n'
              '    set \$chat http://127.0.0.1:8072;\n'
              '    proxy_pass \$chat;\n'
              '}\n',
        ),
    ]) {
      test(name, () {
        expect(
            NginxConf.odooPorts('$http$conf'), (httpPort: 8069, lpPort: null));
        expect(change('$http$conf', 8169, 8172), isNull);
      });
    }
  });

  group('both ports are read, but not every use can be replaced → refused:', () {
    const http = 'location / { proxy_pass http://127.0.0.1:8069; }\n';
    const lp = 'location /longpolling/ { proxy_pass http://127.0.0.1:8072; }\n';
    for (final (name, conf) in [
      (
        'a comment between proxy_pass and its URL',
        '${http}location /longpolling/ { proxy_pass # chat\n'
            '    http://127.0.0.1:8072; }\n',
      ),
      (
        'a comment between server and its address',
        'upstream chat { server # chat\n    127.0.0.1:8072; }\n'
            '${http}location /longpolling/ { proxy_pass http://chat; }\n',
      ),
      (
        'the old http port in a variable with the address',
        '$http${lp}location /web/static {\n'
            '    set \$u http://127.0.0.1:8069;\n'
            '    proxy_pass \$u;\n'
            '}\n',
      ),
      (
        'the old http port alone in a variable',
        '$http${lp}location /web/static {\n'
            '    set \$port 8069;\n'
            '    proxy_pass http://127.0.0.1:\$port;\n'
            '}\n',
      ),
      (
        'the old http port in a map',
        'map \$host \$web { default http://127.0.0.1:8069; }\n'
            '$http${lp}location /web/static { proxy_pass \$web; }\n',
      ),
      (
        'the old http port in a map of \$server_name',
        'map \$server_name \$web { default http://127.0.0.1:8069; }\n'
            '$http${lp}location /web/static { proxy_pass \$web; }\n',
      ),
      (
        'the old http port in a geo',
        'geo \$web { default 127.0.0.1:8069; }\n'
            '$http${lp}location /web/static { proxy_pass http://\$web; }\n',
      ),
      (
        'the old http port in a split_clients',
        'split_clients \$remote_addr \$web { * 127.0.0.1:8069; }\n'
            '$http${lp}location /web/static { proxy_pass http://\$web; }\n',
      ),
      // `return` và `listen` ở đây là path hoặc tên, không phải lệnh.
      for (final path in ['/return', '/payment/return', '/listen'])
        (
          'the old http port in a variable at $path',
          '$http${lp}location $path {\n'
              '    set \$u http://127.0.0.1:8069;\n'
              '    proxy_pass \$u;\n'
              '}\n',
        ),
      (
        'the old http port in a variable named \$return',
        '$http${lp}location /web/static {\n'
            '    set \$return http://127.0.0.1:8069;\n'
            '    proxy_pass \$return;\n'
            '}\n',
      ),
      (
        'a comment between server and its address, in an upstream named listen',
        'upstream listen { server # chat\n    127.0.0.1:8072; }\n'
            '${http}location /longpolling/ { proxy_pass http://listen; }\n',
      ),
      (
        'a comment between proxy_pass and its URL, at /longpolling/return',
        '${http}location /longpolling/return { proxy_pass # chat\n'
            '    http://127.0.0.1:8072; }\n',
      ),
      (
        'a variable that holds exactly the old longpolling port, unused',
        '${http}location /longpolling/ {\n'
            '    if (\$x) { set \$y 8072; }\n'
            '    proxy_pass http://127.0.0.1:8072;\n'
            '}\n',
      ),
    ]) {
      test(name, () {
        expect(NginxConf.odooPorts(conf), (httpPort: 8069, lpPort: 8072));
        expect(change(conf, 8169, 8172), isNull);
        expect(change(conf, 8169, 8169), isNull);
      });
    }

    // Port http mới bằng port longpolling cũ, nên /ws lại trỏ sang http.
    test('the old longpolling port in a variable, and it is the new http port',
        () {
      const conf = '$http${lp}location /ws {\n'
          '    set \$chat http://127.0.0.1:8072;\n'
          '    proxy_pass \$chat;\n'
          '}\n';

      expect(change(conf, 8072, 8073), isNull);
    });
  });

  test('one port on two machines → only refused when that port changes', () {
    const template = 'upstream odoo { server a:8069; server b:8069 backup; }\n'
        'location / { proxy_pass http://odoo/; }\n'
        'location /longpolling/ { proxy_pass http://a:@L; }\n';

    expect(NginxConf.odooPorts(at(template, 0, 8072)),
        (httpPort: 8069, lpPort: 8072));
    expect(change(at(template, 0, 8072), 8169, 8172), isNull);
    expect(change(at(template, 0, 8072), 8069, 8172), at(template, 0, 8172));
  });

  test('the http port also in a variable → edited when that port stays', () {
    const template = 'location / { proxy_pass http://h:8069; }\n'
        'location /longpolling/ { proxy_pass http://h:@L; }\n'
        'location /web/static { set \$u http://h:8069; proxy_pass \$u; }\n';

    expect(change(at(template, 0, 8072), 8069, 8172), at(template, 0, 8172));
  });

  group('the names of this machine count as one:', () {
    for (final name in [
      '127.0.0.1',
      '0.0.0.0',
      '[::1]',
      'host.docker.internal',
    ]) {
      test(name, () {
        String conf(int port) =>
            'server localhost:$port;\nproxy_pass http://$name:$port;\n';

        expect(NginxConf.replacePorts(conf(8069), {8069: 8169}), conf(8169));
      });
    }
  });

  group('comments:', () {
    test('# inside a word on the line of the target → the port changes', () {
      const template = 'location / { proxy_pass http://h:@H; }\n'
          'location /longpolling/ { rewrite ^ /#/x; proxy_pass http://h:@L; }\n';

      expect(change(at(template, 8069, 8072), 8169, 8172),
          at(template, 8169, 8172));
    });

    // Nếu bị coi là lệnh thì conf này không rõ port, và `other` là một máy khác.
    const comment =
        '# location / { proxy_pass http://gone; proxy_pass http://other:8069;\n';
    for (final (name, template) in [
      (
        'as the first character of the file',
        '${comment}location / { proxy_pass http://h:@H; }\n',
      ),
      (
        'after spaces and a tab',
        'location / {\n  \t${comment}proxy_pass http://h:@H; }\n',
      ),
      ('after ;', 'location / { proxy_pass http://h:@H;$comment}\n'),
      ('after {', 'location / {${comment}proxy_pass http://h:@H; }\n'),
      (
        'after }',
        'location / { if (\$x) { return 404; }${comment}proxy_pass http://h:@H; }\n',
      ),
    ]) {
      test('# $name → a comment', () {
        expect(change(at(template, 8069, 0), 8169, 8172),
            at(template, 8169, 0));
      });
    }
  });

  test('/websocket to the http port is not a longpolling port', () {
    const template = 'location /websocket { proxy_pass http://a:@H; }\n'
        'location / { proxy_pass http://a:@H; }\n';

    expect(NginxConf.odooPorts(at(template, 8069, 0)),
        (httpPort: 8069, lpPort: null));
    expect(change(at(template, 8069, 0), 8169, 8172), at(template, 8169, 0));
  });

  // Conf do app tạo thì mẫu cho biết port nào là port nào, kể cả khi chúng bằng
  // nhau. Conf có thể do một máy có kiểu host khác ghi.
  for (final hostNetwork in [true, false]) {
    group('generated (host network: $hostNetwork):', () {
      String odoo(int http, int lp) => NginxTemplates.odooConf(
          domain: 'my-app.x.test',
          httpPort: http,
          longpollingPort: lp,
          useHostNetwork: hostNetwork);
      String generic(int port) => NginxTemplates.genericConf(
          domain: 'my-app.x.test', port: port, useHostNetwork: hostNetwork);

      test('equal ports, then different ones → like a fresh conf', () {
        final equal = change(odoo(8069, 8072), 8169, 8169);

        expect(equal, odoo(8169, 8169));
        expect(NginxConf.isGenerated(equal!), isTrue);
        expect(change(equal, 8269, 8272), odoo(8269, 8272));
      });

      test('one changed byte → equal ports cannot be told apart', () {
        final edited = '${odoo(8069, 8069)}#\n';

        expect(NginxConf.isGenerated(edited), isFalse);
        expect(change(edited, 8169, 8172), isNull);
        expect(change(edited, 8169, 8169), '${odoo(8169, 8169)}#\n');
      });

      test('the generic conf keeps its shape', () {
        expect(NginxConf.isGenerated(generic(3000)), isTrue);
        expect(change(generic(3000), 3111, 8172), generic(3111));
      });
    });
  }
}
