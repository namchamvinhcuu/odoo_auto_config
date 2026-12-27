// Regression test cho hai lần mất dữ liệu: đổi port ghi đè conf người dùng tự viết,
// và gỡ một project làm sập site của project khác dùng chung conf.
//
// ── An toàn ──
// `NginxService.runCommand` luôn là bản giả: nó sửa file hosts giả, không chạy gì.
// Config, conf và hosts nằm trong thư mục tạm, xem `support/mapped_config_io.dart`;
// path khác ném lỗi. Các project không có trên đĩa nên không có lệnh git nào chạy.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/models/command_result.dart';
import 'package:odoo_auto_config/providers/odoo_projects_provider.dart';
import 'package:odoo_auto_config/providers/other_projects_provider.dart';
import 'package:odoo_auto_config/services/nginx_service.dart';
import 'package:odoo_auto_config/services/storage_service.dart';
import 'package:odoo_auto_config/templates/nginx_templates.dart';
import 'package:path/path.dart' as p;

import 'support/folders.dart';
import 'support/mapped_config_io.dart';
import 'support/redirect_config_io.dart';

void main() {
  const localhost = '127.0.0.1\tlocalhost\n';
  const myAppHost = '127.0.0.1\tmy-app.x.test\n';

  late Directory temp;
  late String confDir;
  late File hosts;
  late MappedConfigIO io;
  late List<String> commands;

  setUp(() async {
    final created = await Directory.systemTemp.createTemp('oac_conf_identity_');
    temp = Directory(await created.resolveSymbolicLinks());
    addTearDown(() => temp.delete(recursive: true));
    confDir = p.join(temp.path, 'conf.d');
    Directory(confDir).createSync();
    hosts = File(p.join(temp.path, 'hosts'))
      ..writeAsStringSync('$localhost$myAppHost');
    io = MappedConfigIO(temp.path, nginxSystemFiles)..checkRedirected();
    commands = [];
    final original = NginxService.runCommand;
    addTearDown(() => NginxService.runCommand = original);
    NginxService.runCommand = (_, args) async {
      final command = args.join(' ');
      if (args.contains('reload')) {
        commands.add('reload');
      } else if (RegExp(r"echo '127\.0\.0\.1\t(\S+)'").firstMatch(command)
          case final added?) {
        commands.add('add ${added[1]}');
        hosts.writeAsStringSync('127.0.0.1\t${added[1]}\n',
            mode: FileMode.append);
      } else {
        final domain = RegExp(r'\[\[:space:\]\]\+(\S+?)\[\[:space:\]\]\*\(')
            .firstMatch(command)![1]!
            .replaceAll('[.]', '.');
        commands.add('remove $domain');
        hosts.writeAsStringSync(hosts
            .readAsStringSync()
            .replaceAll('127.0.0.1\t$domain\n', ''));
      }
      return const CommandResult(exitCode: 0, stdout: '', stderr: '');
    };
    // Báo cáo config hỏng là static, nên không được rơi sang test sau.
    addTearDown(StorageService.resetUnreadableConfig);
  });

  Future<T> isolated<T>(Future<T> Function() body) =>
      IOOverrides.runWithIOOverrides(body, io);

  Map<String, Object?> entry(String name, String? subdomain) => {
        'name': name,
        'path': p.join(temp.path, name),
        'type': 'React',
        'description': '',
        'createdAt': '2026-01-01',
        'httpPort': 8069,
        'longpollingPort': 8072,
        'port': 3000,
        'nginxSubdomain': ?subdomain,
      };

  void writeConfig(
          {List<Map<String, Object?>> projects = const [],
          List<Map<String, Object?>> workspaces = const [],
          String suffix = '.x.test'}) =>
      File(p.join(temp.path, configFileName)).writeAsStringSync(jsonEncode({
        'settings': {
          'nginx': {
            'confDir': confDir,
            'domainSuffix': suffix,
            'containerName': 'nginx-test',
          },
        },
        'projects': projects,
        'workspaces': workspaces,
      }));

  List<Object?> listed(String key) => [
        for (final item in (jsonDecode(
                File(p.join(temp.path, configFileName)).readAsStringSync())
            as Map)[key] as List)
          (item as Map)['name'],
      ];

  String odooConf(
          {String domain = 'my-app.x.test', int http = 8069, int lp = 8072}) =>
      NginxTemplates.odooConf(
          domain: domain,
          httpPort: http,
          longpollingPort: lp,
          useHostNetwork: !Platform.isWindows);

  String genericConf({String domain = 'my-app.x.test', int port = 3000}) =>
      NginxTemplates.genericConf(
          domain: domain, port: port, useHostNetwork: !Platform.isWindows);

  /// Conf tự viết: CRLF, tab, port cũ trong comment và ở chỗ không phải đích, một
  /// port khác, không có xuống dòng ở cuối. `@H` và `@L` là chỗ được phép đổi.
  const handWritten = '# Ứng dụng: http 8069, proxy_pass http://127.0.0.1:8069;\r\n'
      'server {\r\n'
      '    listen 8069;\r\n'
      '    server_name my-app.x.test;  \r\n'
      '\tlocation /websocket { proxy_pass http://127.0.0.1:@L; }\r\n'
      '    location / {\r\n'
      '        # proxy_pass http://127.0.0.1:8072;\r\n'
      '        proxy_pass   http://127.0.0.1:@H;  # server a:8069\r\n'
      '    }\r\n'
      '    location /longpolling/ { proxy_pass http://127.0.0.1:@L/; }\n'
      '    location /static/ { proxy_pass http://127.0.0.1:9000/8069/; }\n'
      '}';
  String written(int http, int lp) =>
      handWritten.replaceAll('@H', '$http').replaceAll('@L', '$lp');

  // Bản chụp giữ mỗi byte thành một ký tự, nên so được cả CRLF và byte lạ.
  String bytes(String text) => latin1.decode(utf8.encode(text));
  Map<String, String> confs(Map<String, String> files) =>
      fill(confDir, files.map((name, text) => MapEntry(name, bytes(text))));

  group('changing the ports of an Odoo project', () {
    Future<String?> update({int http = 8169, int lp = 8172}) =>
        isolated(() => NginxService.updateOdooPorts(
            subdomain: 'my-app', httpPort: http, longpollingPort: lp));

    setUp(() => writeConfig(projects: [entry('demo', 'my-app')]));

    for (final fileName in ['my_app.conf', 'my-app.conf']) {
      test('$fileName, hand-written → every other byte is kept', () async {
        confs({fileName: written(8069, 8072)});

        expect(await update(), isNull);

        expect(snapshot(confDir), {fileName: bytes(written(8169, 8172))});
        expect(commands, ['reload']);
      });
    }

    test('swapped ports do not run into each other', () async {
      confs({'my_app.conf': written(8069, 8072)});

      expect(await update(http: 8072, lp: 8069), isNull);

      expect(snapshot(confDir), {'my_app.conf': bytes(written(8072, 8069))});
    });

    test('one port for both in the conf and in the app → replaced', () async {
      confs({'my_app.conf': written(8069, 8069)});

      expect(await update(http: 8169, lp: 8169), isNull);

      expect(snapshot(confDir), {'my_app.conf': bytes(written(8169, 8169))});
    });

    test('no longpolling block → only the http port changes', () async {
      String conf(int port) => 'server_name my-app.x.test;\n'
          'location /ws { proxy_pass http://a:$port; }\n'
          'location / { proxy_pass http://a:$port; }\n';
      confs({'my_app.conf': conf(8069)});

      expect(await update(), isNull);

      expect(snapshot(confDir), {'my_app.conf': conf(8169)});
    });

    test('several blocks for / with the same port → replaced', () async {
      String conf(int port) =>
          'server { location / { proxy_pass http://a:$port; } }\n' * 2;
      confs({'my_app.conf': conf(8069)});

      expect(await update(), isNull);

      expect(snapshot(confDir), {'my_app.conf': conf(8169)});
    });

    test('a commented block for / is not another port', () async {
      String conf(int port) => '# location / { proxy_pass http://a:3000; }\n'
          'location / { proxy_pass http://a:$port; }\n';
      confs({'my_app.conf': conf(8069)});

      expect(await update(), isNull);

      expect(snapshot(confDir), {'my_app.conf': conf(8169)});
    });

    /// Site cũ ở [old] dùng cùng port 8069 với project.
    String withOldSite(String old, {int http = 8069, int lp = 8072}) =>
        'server_name my-app.x.test;\r\n'
        'location / { proxy_pass http://127.0.0.1:$http; }\r\n'
        'location /old { proxy_pass http://$old; }\r\n'
        'location /longpolling/ { proxy_pass http://127.0.0.1:$lp; }';

    test('another machine on the http port, only longpolling changes → edited',
        () async {
      confs({'my_app.conf': withOldSite('192.168.1.5:8069')});

      expect(await update(http: 8069), isNull);

      expect(snapshot(confDir),
          {'my_app.conf': withOldSite('192.168.1.5:8069', lp: 8172)});
      expect(commands, ['reload']);
    });

    test('localhost and 127.0.0.1 on the http port → both change', () async {
      confs({'my_app.conf': withOldSite('localhost:8069')});

      expect(await update(), isNull);

      expect(snapshot(confDir), {
        'my_app.conf': withOldSite('localhost:8169', http: 8169, lp: 8172),
      });
      expect(commands, ['reload']);
    });

    for (final (name, conf, found) in [
      (
        'another machine on the http port',
        withOldSite('192.168.1.5:8069'),
        '8069, 8072',
      ),
      (
        'the old http port also in a variable',
        'location / { proxy_pass http://127.0.0.1:8069; }\n'
            'location /longpolling/ { proxy_pass http://127.0.0.1:8072; }\n'
            'location /web/static {\n'
            '    set \$u http://127.0.0.1:8069;\n'
            '    proxy_pass \$u;\n'
            '}\n',
        '8069, 8072',
      ),
      (
        '/longpolling/ behind a variable that holds the whole address',
        'location / { proxy_pass http://127.0.0.1:8069; }\n'
            'location /longpolling/ {\n'
            '    set \$chat http://127.0.0.1:8072;\n'
            '    proxy_pass \$chat;\n'
            '}\n',
        '8069',
      ),
      (
        'one port for both, but two in the app',
        'location / { proxy_pass http://a:8069; }\n'
            'location /longpolling/ { proxy_pass http://a:8069; }\n',
        '8069',
      ),
      (
        'two blocks for / with different ports',
        'server { location / { proxy_pass http://a:8069; } }\n'
            'server { location / { proxy_pass http://a:3000; } }\n'
            'server { location /longpolling/ { proxy_pass http://a:8072; } }\n',
        '8069, 3000, 8072',
      ),
      (
        'two longpolling blocks with different ports',
        'location / { proxy_pass http://a:8069; }\n'
            'location /longpolling { proxy_pass http://a:8072; }\n'
            'location /longpolling/ { proxy_pass http://a:3000; }\n',
        '8069, 8072, 3000',
      ),
      (
        'no longpolling block, and a port that may be anything',
        'location / { proxy_pass http://a:8069; }\n'
            'location /api { proxy_pass http://a:9000; }\n',
        '8069, 9000',
      ),
      (
        'only a commented block for /',
        '# location / { proxy_pass http://a:8069; }\n'
            'location /api { proxy_pass http://a:9000; }\n',
        '9000',
      ),
      (
        'an upstream that is not in this file',
        'location / { proxy_pass http://odoo; }\n'
            'location /longpolling/ { proxy_pass http://a:8072; }\n',
        '8072',
      ),
    ]) {
      test('$name → throws and changes nothing', () async {
        final before = confs({'my_app.conf': conf});

        await expectLater(
            update(),
            throwsA(isA<NginxPortsUnclearException>()
                .having((e) => e.fileName, 'fileName', 'my_app.conf')
                .having((e) => e.found.join(', '), 'found', found)
                .having((e) => e.wanted, 'wanted',
                    'HTTP 8169, longpolling 8172')));

        expect(snapshot(confDir), before);
        expect(commands, isEmpty);
      });
    }

    test('no conf → writes the one the app generates', () async {
      hosts.writeAsStringSync(localhost);

      expect(await update(), isNull);

      expect(snapshot(confDir),
          {'my_app.conf': odooConf(http: 8169, lp: 8172)});
      expect(hosts.readAsStringSync(), '$localhost$myAppHost');
      expect(commands, ['add my-app.x.test', 'reload']);
    });
  });

  test('changing the port of a workspace edits a conf named exactly my-app.conf',
      () async {
    writeConfig(workspaces: [entry('web', 'my-app')]);
    String conf(int port) => '# mine: 3000\r\nproxy_pass http://a:$port;';
    confs({'my-app.conf': conf(3000)});

    expect(
        await isolated(() => NginxService.updateGenericPort(
            subdomain: 'my-app', oldPort: 3000, newPort: 3111)),
        isNull);

    expect(snapshot(confDir), {'my-app.conf': conf(3111)});
  });

  group('removing', () {
    Future<NginxRemoval> remove(String subdomain) =>
        isolated(() => NginxService.removeNginx(subdomain));

    NginxRemoval removed(
            {String? warning, bool shared = false, String? keptAs}) =>
        (
          domain: 'my-app.x.test',
          warning: warning,
          shared: shared,
          keptAs: keptAs,
        );

    /// Xóa mục [name] khỏi danh sách [key], như nút xóa của app.
    Future<void> delete(String key, String name, {bool shared = false}) async {
      final window = ProviderContainer();
      addTearDown(window.dispose);
      final result = await isolated(() async {
        if (key == 'projects') {
          final state = await window.read(odooProjectsProvider.future);
          return window.read(odooProjectsProvider.notifier).deleteProject(
              state.projects.singleWhere((project) => project.name == name));
        }
        final state = await window.read(otherProjectsProvider.future);
        return window.read(otherProjectsProvider.notifier).deleteWorkspace(
            state.workspaces.singleWhere((ws) => ws.name == name));
      });
      expect(result.error, isNull);
      expect(result.nginx?.warning, isNull);
      expect(result.nginx?.shared, shared);
      expect(result.nginx?.keptAs, isNull);
    }

    void expectGone() {
      expect(snapshot(confDir), isEmpty);
      expect(hosts.readAsStringSync(), localhost);
      expect(commands, ['remove my-app.x.test', 'reload']);
    }

    // `my-app` và `my_app` là cùng một file, `my_app.conf`.
    for (final (aKey, bKey) in [
      ('projects', 'projects'),
      ('projects', 'workspaces'),
      ('workspaces', 'projects'),
      ('workspaces', 'workspaces'),
    ]) {
      for (final (aSub, bSub) in [
        ('my-app', 'my-app'),
        ('my-app', 'my_app'),
        ('my_app', 'my-app'),
      ]) {
        test(
            'B ($bKey, $bSub) while A ($aKey, $aSub) uses the same conf → the '
            'site stays until A is deleted too', () async {
          final entries = [(aKey, entry('A', aSub)), (bKey, entry('B', bSub))];
          List<Map<String, Object?>> of(String key) =>
              [for (final (k, e) in entries) if (k == key) e];
          writeConfig(projects: of('projects'), workspaces: of('workspaces'));
          final before = confs({'my_app.conf': genericConf()});

          await delete(bKey, 'B', shared: true);

          expect(snapshot(confDir), before);
          expect(hosts.readAsStringSync(), '$localhost$myAppHost');
          expect(commands, isEmpty);
          expect(listed(bKey), isNot(contains('B')));
          expect(listed(aKey), contains('A'));

          await delete(aKey, 'A');

          expectGone();
          expect(listed(aKey), isEmpty);
        });
      }
    }

    test('an entry linked to another conf does not keep this one', () async {
      writeConfig(
          projects: [entry('A', 'my-app'), entry('B', 'other'), entry('C', null)]);
      confs({
        'my_app.conf': odooConf(),
        'other.conf': odooConf(domain: 'other.x.test'),
      });

      expect(await remove('my-app'), removed());

      expect(snapshot(confDir),
          {'other.conf': odooConf(domain: 'other.x.test')});
      expect(hosts.readAsStringSync(), localhost);
    });

    test('two links to a conf that is gone keep the hosts entry', () async {
      writeConfig(projects: [entry('A', 'my-app'), entry('B', 'my-app')]);

      expect(await remove('my-app'), removed(shared: true));

      expect(commands, isEmpty);
    });

    // Hai conf cùng phục vụ một tên: B giữ tên file cũ nên hosts được suy từ
    // server_name, và dòng đó là của A. Cả hai file đều phục vụ my-app thì hai mục
    // cùng dẫn về my_app.conf, nên B được coi là dùng chung với A.
    for (final (aSub, aFile, bSub, bFile, shared) in [
      ('my-app', 'my-app.conf', 'my_app', 'my_app.conf', true),
      ('my-app', 'my_app.conf', 'copy', 'copy.conf', false),
    ]) {
      test('B ($bFile) that serves the domain of A ($aFile) → A stays reachable',
          () async {
        writeConfig(projects: [entry('A', aSub), entry('B', bSub)]);
        confs({aFile: odooConf(), bFile: odooConf(http: 8169, lp: 8172)});

        await delete('projects', 'B', shared: shared);

        expect(snapshot(confDir), containsPair(aFile, odooConf()));
        expect(hosts.readAsStringSync(), '$localhost$myAppHost');
      });
    }

    for (final (first, last, left) in [
      ('A', 'B', 'copy.conf'),
      ('B', 'A', 'my_app.conf'),
    ]) {
      test(
          'my_app.conf (A) and copy.conf (B) serve one name: $first, then $last '
          '→ the hosts entry goes with the last one', () async {
        writeConfig(projects: [entry('A', 'my-app'), entry('B', 'copy')]);
        final before = confs({
          'my_app.conf': odooConf(),
          'copy.conf': odooConf(http: 8169, lp: 8172),
        });

        await delete('projects', first);

        expect(snapshot(confDir), {left: before[left]});
        expect(hosts.readAsStringSync(), '$localhost$myAppHost');
        expect(commands, ['reload']);
        commands.clear();

        await delete('projects', last);

        expectGone();
      });
    }

    // Conf đã gỡ còn nằm trong thư mục, nhưng nginx không đọc nó nữa.
    test('a kept conf does not count as one that serves the name', () async {
      writeConfig(projects: [entry('A', 'my-app')]);
      confs({
        'my_app.conf': odooConf(),
        'my_app.conf.removed-2026-01-01T00-00-00.000': odooConf(),
      });

      expect(await remove('my-app'), removed());

      expect(hosts.readAsStringSync(), localhost);
    });

    for (final (name, conf, edit) in <(String, String, Future<String?> Function())>[
      (
        'Odoo',
        odooConf(),
        () => NginxService.updateOdooPorts(
            subdomain: 'my-app', httpPort: 8169, longpollingPort: 8172),
      ),
      (
        'generic',
        genericConf(),
        () => NginxService.updateGenericPort(
            subdomain: 'my-app', oldPort: 3000, newPort: 3111),
      ),
    ]) {
      test('a generated $name conf is deleted, also after a port change',
          () async {
        writeConfig(projects: [entry('A', 'my-app')]);
        final before = confs({'my_app.conf': conf});
        expect(await isolated(edit), isNull);
        expect(snapshot(confDir), isNot(before));
        commands.clear();

        expect(
            await remove('my-app'), removed());

        expectGone();
      });
    }

    // Conf có thể do một máy khác ghi, hoặc do bản app cũ.
    for (final hostNetwork in [true, false]) {
      test('a generated conf is deleted (host network: $hostNetwork)', () async {
        writeConfig(projects: [entry('A', 'my-app')]);
        confs({
          'my_app.conf': NginxTemplates.odooConf(
              domain: 'my-app.x.test',
              httpPort: 8069,
              longpollingPort: 8072,
              useHostNetwork: hostNetwork),
        });

        expect(
            await remove('my-app'), removed());

        expectGone();
      });
    }

    for (final (name, fileName, content) in [
      ('a line added by hand', 'my_app.conf', '${odooConf()}# mine\n'),
      (
        'one port changed by hand',
        'my_app.conf',
        odooConf().replaceFirst(':8069', ':8070'),
      ),
      ('CRLF', 'my_app.conf', odooConf().replaceAll('\n', '\r\n')),
      ('a conf written by hand', 'my-app.conf', written(8069, 8072)),
    ]) {
      test('$name → renamed with its bytes intact, and no longer loaded',
          () async {
        writeConfig(projects: [entry('A', 'my-app')]);
        confs({fileName: content});

        final removal = await remove('my-app');

        final keptAs = removal.keptAs!;
        expect(removal, removed(keptAs: keptAs));
        expect(keptAs, startsWith('$fileName.removed-'));
        expect(keptAs, isNot(endsWith('.conf')));
        // Tên file trên Windows không được có dấu hai chấm.
        expect(keptAs, isNot(contains(':')));
        expect(snapshot(confDir), {keptAs: bytes(content)});
        expect(hosts.readAsStringSync(), localhost);
        expect(commands, ['remove my-app.x.test', 'reload']);
      });
    }

    test('a conf that is not UTF-8 → renamed with its bytes intact', () async {
      writeConfig(projects: [entry('A', 'my-app')]);
      const content = '# caf\xe9 \xff\r\nserver_name my-app.x.test;';
      fill(confDir, {'my_app.conf': content});

      final removal = await remove('my-app');

      expect(removal.warning, isNull);
      expect(snapshot(confDir), {removal.keptAs!: content});
      expect(hosts.readAsStringSync(), localhost);
    });

    test('no conf → warning, and the hosts entry is removed', () async {
      writeConfig(projects: [entry('A', 'my-app')]);

      expect(await remove('my-app'),
          removed(warning: 'conf: my_app.conf not found in $confDir'));

      expectGone();
    });

    // Các conf trong thư mục vẫn đọc, xóa và đổi tên được, chỉ không liệt kê được.
    for (final (name, content) in [
      ('generated', odooConf()),
      ('hand-written', written(8069, 8072)),
    ]) {
      test('$name, in a folder that cannot be listed → throws, nothing changes',
          () async {
        writeConfig(projects: [entry('A', 'my-app')]);
        final before = confs({'my_app.conf': content});
        lockFolder(confDir, mode: '333');

        await expectLater(
            remove('my-app'), throwsA(isA<FileSystemException>()));

        unlockFolder(confDir);
        expect(snapshot(confDir), before);
        expect(hosts.readAsStringSync(), '$localhost$myAppHost');
        expect(commands, isEmpty);
      });
    }

    test('an old link that holds the file name → removes the served domain',
        () async {
      writeConfig(projects: [entry('A', 'my_app')]);
      confs({'my_app.conf': odooConf()});

      expect(await remove('my_app'), removed());

      expectGone();
    });
  });

  // `my-app` khớp cả hai tên file. Conf nào phục vụ my-app thì là của mục này; conf
  // kia là của người khác và không được đụng tới.
  group('my_app.conf and my-app.conf both exist', () {
    const foreign = '# not ours\r\n'
        'server {\r\n'
        '    server_name shop.x.test;\r\n'
        '    location / { proxy_pass http://127.0.0.1:5000; }\r\n'
        '}\r\n';

    for (final (ours, theirs) in [
      ('my_app.conf', 'my-app.conf'),
      ('my-app.conf', 'my_app.conf'),
    ]) {
      group('$ours serves the name:', () {
        setUp(() => writeConfig(
            projects: [entry('A', 'my-app')],
            workspaces: [entry('Web', 'shop')]));

        test('Odoo ports', () async {
          confs({ours: odooConf(), theirs: foreign});

          expect(
              await isolated(() => NginxService.updateOdooPorts(
                  subdomain: 'my-app', httpPort: 8169, longpollingPort: 8172)),
              isNull);

          expect(snapshot(confDir),
              {ours: odooConf(http: 8169, lp: 8172), theirs: foreign});
          expect(commands, ['reload']);
        });

        test('generic port', () async {
          confs({ours: genericConf(), theirs: foreign});

          expect(
              await isolated(() => NginxService.updateGenericPort(
                  subdomain: 'my-app', oldPort: 3000, newPort: 3111)),
              isNull);

          expect(snapshot(confDir),
              {ours: genericConf(port: 3111), theirs: foreign});
        });

        test('removal', () async {
          confs({ours: odooConf(), theirs: foreign});

          final removal =
              await isolated(() => NginxService.removeNginx('my-app'));

          expect(removal, (
            domain: 'my-app.x.test',
            warning: null,
            shared: false,
            keptAs: null,
          ));
          expect(snapshot(confDir), {theirs: foreign});
          expect(hosts.readAsStringSync(), localhost);
        });

        test('reading the ports, and the domain', () async {
          confs({ours: odooConf(), theirs: foreign});

          expect(
              await isolated(() =>
                  NginxService.parseOdooPorts(confDir, 'my-app', '.x.test')),
              (httpPort: 8069, lpPort: 8072));
          expect(await isolated(() => NginxService.siteDomain('my-app')),
              'my-app.x.test');
        });
      });
    }

    test('both serve the name → only my_app.conf goes, the site stays', () async {
      writeConfig(projects: [entry('A', 'my-app')]);
      final mine = written(5000, 5001);
      confs({'my_app.conf': odooConf(), 'my-app.conf': mine});

      await isolated(() => NginxService.removeNginx('my-app'));

      expect(snapshot(confDir), {'my-app.conf': bytes(mine)});
      expect(hosts.readAsStringSync(), '$localhost$myAppHost');
      expect(commands, ['reload']);
    });
  });

  // Danh sách mà người dùng đã chọn có thể cũ vài phút.
  for (final (name, setup) in <(String, Future<Object> Function())>[
    (
      'Odoo',
      () => NginxService.setupOdoo(
          subdomain: 'my-app', httpPort: 8069, longpollingPort: 8072),
    ),
    (
      'generic',
      () => NginxService.setupGeneric(subdomain: 'my-app', port: 3000),
    ),
  ]) {
    for (final fileName in ['my_app.conf', 'my-app.conf']) {
      test('$name setup refuses to replace $fileName', () async {
        writeConfig(projects: [entry('A', null)]);
        final before = confs({fileName: '# mine\n'});

        await expectLater(
            isolated(setup),
            throwsA(isA<Exception>().having((e) => '$e', 'message',
                contains('${p.join(confDir, fileName)} already exists'))));

        expect(snapshot(confDir), before);
        expect(commands, isEmpty);
      });
    }
  }

  test('equal ports, then different ones, then removal → nothing is left',
      () async {
    writeConfig(projects: [entry('A', 'my-app')]);
    confs({'my_app.conf': odooConf()});
    for (final (http, lp) in [(8169, 8169), (8269, 8272)]) {
      expect(
          await isolated(() => NginxService.updateOdooPorts(
              subdomain: 'my-app', httpPort: http, longpollingPort: lp)),
          isNull);
      expect(snapshot(confDir), {'my_app.conf': odooConf(http: http, lp: lp)});
    }

    final removal = await isolated(() => NginxService.removeNginx('my-app'));

    expect(removal.keptAs, isNull);
    expect(snapshot(confDir), isEmpty);
  });

  group('siteDomain', () {
    Future<String> site(String subdomain) =>
        isolated(() => NginxService.siteDomain(subdomain));

    for (final suffix in ['.x.test', 'x.test']) {
      test('suffix $suffix: an old link my_app opens my-app', () async {
        writeConfig(suffix: suffix);
        confs({'my_app.conf': odooConf()});

        expect(await site('my_app'), 'my-app.x.test');
        expect(await site('my-app'), 'my-app.x.test');
      });
    }

    test('a conf that serves several names opens the linked one', () async {
      writeConfig();
      confs({'my_app.conf': 'server_name first.x.test my-app.x.test;'});

      expect(await site('my-app'), 'my-app.x.test');
    });

    for (final (name, files) in [
      ('no conf', <String, String>{}),
      ('a conf without a name', {'my_app.conf': 'listen 80;'}),
      ('a conf of another domain', {'my_app.conf': 'server_name a.y.test;'}),
    ]) {
      test('$name → the linked name', () async {
        writeConfig();
        confs(files);

        expect(await site('my_app'), 'my_app.x.test');
      });
    }

    test('a folder or conf that cannot be read → the linked name', () async {
      writeConfig();
      confs({'my_app.conf': odooConf()});
      lockFolder(p.join(confDir, 'my_app.conf'), mode: '000');
      expect(await site('my_app'), 'my_app.x.test');

      lockFolder(confDir, mode: '000');
      expect(await site('my_app'), 'my_app.x.test');
      // Gỡ khóa trước khi thư mục tạm bị xóa.
      unlockFolder(confDir);
    });

    test('no nginx settings → does not throw', () async {
      File(p.join(temp.path, configFileName)).writeAsStringSync('{}');

      expect(await site('my-app'), 'my-app.');
    });
  });

  group('the list of confs', () {
    Future<Set<String>> existing([String suffix = '.x.test']) =>
        isolated(() => NginxService.getExistingSubdomains(confDir, suffix));

    for (final suffix in ['.x.test', 'x.test']) {
      test('suffix $suffix: my_app.conf that serves my-app gives my-app',
          () async {
        confs({'my_app.conf': odooConf()});

        expect(await existing(suffix), {'my-app'});
      });
    }

    test('a hand-written my-app.conf gives my-app, whose ports are found',
        () async {
      confs({'my-app.conf': written(8069, 8072)});

      expect(await existing(), {'my-app'});
      expect(
          await isolated(() =>
              NginxService.parseOdooPorts(confDir, 'my-app', '.x.test')),
          (httpPort: 8069, lpPort: 8072));
    });

    for (final (name, content, expected) in [
      ('a name that leads to another file', 'server_name other.x.test;', 'my_app'),
      ('a name of another domain', 'server_name my-app.y.test;', 'my_app'),
      ('no server_name', 'listen 80;', 'my_app'),
      ('a commented server_name', '# server_name my-app.x.test;', 'my_app'),
      ('only a wildcard', 'server_name *.x.test;', 'my_app'),
      ('only a regular expression', 'server_name ~^my.app.x.test;', 'my_app'),
      ('only the bare suffix', 'server_name .x.test;', 'my_app'),
      (
        'the right name among others',
        'server_name *.x.test ~^a.x.test\n  other.x.test my-app.x.test;',
        'my-app',
      ),
    ]) {
      test('$name → $expected', () async {
        confs({'my_app.conf': content});

        expect(await existing(), {expected});
      });
    }

    // `*` cũng được đổi thành `_`, nên nó dẫn về đúng file này.
    test('_.conf with a wildcard → _', () async {
      confs({'_.conf': 'server_name *.x.test;'});

      expect(await existing(), {'_'});
    });

    test('a conf that cannot be read is listed by its file name', () async {
      confs({'my_app.conf': odooConf(), 'locked.conf': 'x'});
      fill(confDir, {'binary.conf': '\xff\xfe server_name a.x.test;'});
      lockFolder(p.join(confDir, 'locked.conf'), mode: '000');

      expect(await existing(), {'my-app', 'locked', 'binary'});
    });

    test('other files and removed confs are not listed', () async {
      confs({
        'my_app.conf': odooConf(),
        'old.conf.removed-2026-01-01T00-00-00.000': odooConf(),
        'notes.txt': '',
      });

      expect(await existing(), {'my-app'});
    });

    test('a folder that is not there gives an empty list', () async {
      Directory(confDir).deleteSync();

      expect(await existing(), isEmpty);
    });
  });

  group('getUsedPorts', () {
    test('follows the linked subdomain, not the project name', () async {
      writeConfig(
        projects: [entry('Shop', 'my-app')],
        workspaces: [entry('Site', 'web-ui')],
      );
      confs({'my_app.conf': '', 'web-ui.conf': ''});

      expect(await isolated(NginxService.getUsedPorts),
          {8069: 'Shop', 8072: 'Shop', 3000: 'Site'});
    });

    test('leaves out entries without a link, or whose conf is gone', () async {
      writeConfig(
        projects: [entry('shop', null), entry('gone', 'gone')],
        workspaces: [entry('site', null), entry('empty', '')],
      );
      // Tên file trùng tên project, nhưng project không liên kết với nó.
      confs({'shop.conf': '', 'site.conf': '', 'empty.conf': '', '.conf': ''});

      expect(await isolated(NginxService.getUsedPorts), isEmpty);
    });
  });
}
