// Regression test cho bug: port của project nằm ở ba nơi (config, odoo.conf hoặc
// launch.json, nginx conf). Một lần cập nhật dở dang bị quên khi mở lại dialog,
// không có gì cho thấy điều đó, và nginx bị trỏ sang port mà Odoo không dùng.
//
// Màn hình, provider và file đều là thật, trong thư mục tạm, xem
// `support/redirect_config_io.dart`. Mọi lệnh của `NginxService` là bản giả.
// `launch.json` chỉ trả lời phần đọc và ghi port; dialog thì chờ mãi ở đó, nên
// không bao giờ hỏi docker/Postgres thật.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/l10n/app_localizations.dart';
import 'package:odoo_auto_config/models/command_result.dart';
import 'package:odoo_auto_config/screens/odoo_projects/odoo_projects_screen.dart';
import 'package:odoo_auto_config/screens/odoo_projects/project_info_dialog.dart';
import 'package:odoo_auto_config/services/nginx_service.dart';
import 'package:odoo_auto_config/services/storage_service.dart';
import 'package:odoo_auto_config/templates/nginx_templates.dart';
import 'package:path/path.dart' as p;

import 'support/mapped_config_io.dart';
import 'support/redirect_config_io.dart';
import 'support/widget_io.dart';

/// `launch.json` trả lời sau khi [gate] mở.
class _LateFile extends ObservedFile {
  _LateFile(super.real, this.gate);

  final Future<void> gate;

  @override
  Future<bool> exists() async {
    await gate;
    return super.exists();
  }
}

base class _PortsIO extends MappedConfigIO {
  _PortsIO(super.tempDir, super.files);

  /// Khác null = lần hỏi `launch.json` kế tiếp về port phải chờ gate này.
  Completer<void>? nextGate;

  /// Tên các file đã được mở, theo thứ tự.
  final opened = <String>[];

  /// Tên các conf đã bị ghi.
  final writes = <String>[];

  @override
  File createFile(String path) {
    final name = p.basename(path);
    opened.add(name);
    if (name == 'launch.json') {
      // Danh sách cho phép: ai khác hỏi thì không bao giờ được trả lời.
      final caller = StackTrace.current.toString();
      launchJsonHangs = !caller.contains('OdooConfService.readPorts') &&
          !caller.contains('OdooConfService.updatePorts');
      final gate = nextGate;
      if (!launchJsonHangs && gate != null) {
        nextGate = null;
        return _LateFile(super.createFile(path), gate.future);
      }
    }
    final file = super.createFile(path);
    return name.endsWith('.conf')
        ? ObservedFile(file, onWrite: (_, _) async => writes.add(name))
        : file;
  }
}

void main() {
  final l10n = lookupAppLocalizations(const Locale('en'));
  const oldPorts = (8069, 8072);
  const newPorts = (8169, 8172);
  const reload = ['exec', 'nginx-test', 'nginx', '-s', 'reload'];

  late Directory temp;
  late File config;
  late File odooConf;
  late File nginxConf;
  late File launch;
  late _PortsIO io;
  late List<List<String>> commands;

  String odoo((int, int) ports) =>
      'http_port = ${ports.$1}\nlongpolling_port = ${ports.$2}\n';
  String nginx((int, int) ports) => NginxTemplates.odooConf(
      domain: 'demo.x.test', httpPort: ports.$1, longpollingPort: ports.$2);

  setUp(() async {
    final created = await Directory.systemTemp.createTemp('oac_mismatch_');
    temp = Directory(await created.resolveSymbolicLinks());
    addTearDown(() => temp.delete(recursive: true));
    for (final name in ['demo/.vscode', 'conf.d']) {
      Directory(p.join(temp.path, name)).createSync(recursive: true);
    }
    config = File(p.join(temp.path, configFileName));
    odooConf = File(p.join(temp.path, 'demo', 'odoo.conf'));
    launch = File(p.join(temp.path, 'demo', '.vscode', 'launch.json'));
    nginxConf = File(p.join(temp.path, 'conf.d', 'demo.conf'));
    File(p.join(temp.path, 'hosts')).writeAsStringSync('127.0.0.1 localhost\n');

    io = _PortsIO(temp.path, nginxSystemFiles)..checkRedirected();
    io.opened.clear();
    commands = [];
    final original = NginxService.runCommand;
    addTearDown(() => NginxService.runCommand = original);
    NginxService.runCommand = (_, args) async {
      commands.add(args);
      return const CommandResult(exitCode: 0, stdout: '', stderr: '');
    };
    addTearDown(StorageService.resetUnreadableConfig);
    IOOverrides.global = io;
    addTearDown(() => IOOverrides.global = null);
  });

  /// Ghi port vào ba nơi.
  void arrange(
      {required (int, int) saved,
      required (int, int) inOdoo,
      required (int, int) inNginx}) {
    odooConf.writeAsStringSync(odoo(inOdoo));
    nginxConf.writeAsStringSync(nginx(inNginx));
    config.writeAsStringSync(jsonEncode({
      'settings': {
        'gridView': false,
        'nginx': {
          'confDir': p.join(temp.path, 'conf.d'),
          'domainSuffix': '.x.test',
          'containerName': 'nginx-test',
        },
      },
      'projects': [
        {
          'name': 'demo',
          'path': p.join(temp.path, 'demo'),
          'httpPort': saved.$1,
          'longpollingPort': saved.$2,
          'nginxSubdomain': 'demo',
        },
      ],
    }));
    io.writes.clear();
  }

  final dialog = find.byType(ProjectInfoDialog);

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
  }

  /// Các dòng cảnh báo lệch port đang hiện trong dialog.
  List<String> warnings(WidgetTester tester) => [
        for (final text in tester.widgetList<Text>(find.descendant(
            of: dialog, matching: find.textContaining('still uses'))))
          text.data!,
      ];

  String odooAt(String ports) => l10n.portMismatch('Odoo', ports);
  String nginxAt(String ports) => l10n.portMismatch('Nginx', ports);

  Future<void> openInfo(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1600, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('en'),
        home: const Scaffold(body: OdooProjectsScreen()),
      ),
    ));
    await pumpUntil(tester, 'danh sách hiện ra',
        () => find.text('demo').evaluate().isNotEmpty);
    await tester.tap(find.byIcon(Icons.info_outline));
    await pumpUntil(
        tester, 'dialog thông tin', () => dialog.evaluate().isNotEmpty);
    await settle(tester);
  }

  Future<void> edit(WidgetTester tester) async {
    await tester
        .tap(find.descendant(of: dialog, matching: find.byIcon(Icons.edit)));
    await settle(tester);
  }

  Future<void> type(WidgetTester tester, (int, int) ports) async {
    for (final (label, port) in [
      (l10n.httpPort, ports.$1),
      (l10n.longpollingPort, ports.$2),
    ]) {
      await tester.enterText(find.widgetWithText(TextField, label), '$port');
    }
  }

  /// Bấm Save rồi đọc hết hàng đợi SnackBar.
  Future<List<String>> save(WidgetTester tester) async {
    await tester.tap(find.widgetWithText(FilledButton, l10n.save));
    await pumpUntil(tester, 'lưu xong',
        () => find.widgetWithText(FilledButton, l10n.save).evaluate().isEmpty);
    final messages = <String>[];
    while (messages.lastOrNull != l10n.saved) {
      await pumpUntil(tester, 'SnackBar',
          () => find.byType(SnackBar).evaluate().isNotEmpty);
      final bar = tester.widget<SnackBar>(find.byType(SnackBar));
      messages.add((bar.content as Text).data!);
      // Trong `runAsync` nó hết hạn theo giờ thật, nên đóng luôn để khỏi chờ.
      ScaffoldMessenger.of(tester.element(find.byType(SnackBar)))
          .hideCurrentSnackBar();
      await settle(tester);
    }
    return messages;
  }

  for (final (name, inOdoo, inNginx, expected) in [
    (
      'odoo.conf và nginx đều ở port cũ',
      oldPorts,
      oldPorts,
      // Nginx đúng với Odoo, nên chỉ nêu Odoo.
      [odooAt('HTTP 8069, longpolling 8072')],
    ),
    (
      'chỉ nginx ở port cũ',
      newPorts,
      oldPorts,
      [nginxAt('HTTP 8069, longpolling 8072')],
    ),
    (
      'chỉ odoo.conf ở port cũ',
      oldPorts,
      newPorts,
      [odooAt('HTTP 8069, longpolling 8072')],
    ),
    (
      'chỉ longpolling của nginx ở port cũ',
      newPorts,
      (8169, 8072),
      [nginxAt('longpolling 8072')],
    ),
    (
      'chỉ HTTP port của odoo.conf ở port cũ',
      (8069, 8172),
      newPorts,
      [odooAt('HTTP 8069')],
    ),
  ]) {
    testWidgets('$name → mở dialog thì thấy, lưu không đổi gì thì sửa cả hai',
        (tester) async {
      arrange(saved: newPorts, inOdoo: inOdoo, inNginx: inNginx);
      await tester.runAsync(() async {
        await openInfo(tester);
        // Dialog đọc port ở nền, máy bận thì lâu hơn `settle`.
        await pumpUntil(
            tester, 'cảnh báo', () => warnings(tester).isNotEmpty);
        expect(warnings(tester), expected);
        await edit(tester);
        expect(warnings(tester), expected);
        // Chỉ xem thì chưa sửa gì.
        expect(io.writes, isEmpty);

        expect(await save(tester), [l10n.saved]);
        expect(warnings(tester), isEmpty);
      });

      expect(odooConf.readAsStringSync(), odoo(newPorts));
      expect(nginxConf.readAsStringSync(), nginx(newPorts));
      expect(commands, [reload]);
    });
  }

  testWidgets('không lệch → không cảnh báo, lưu không ghi conf hay reload nginx',
      (tester) async {
    arrange(saved: newPorts, inOdoo: newPorts, inNginx: newPorts);
    await tester.runAsync(() async {
      await openInfo(tester);
      expect(warnings(tester), isEmpty);
      await edit(tester);
      await tester.enterText(
          find.widgetWithText(TextField, 'demo').first, 'renamed');

      expect(await save(tester), [l10n.saved]);
      expect(warnings(tester), isEmpty);
    });

    expect(io.writes, isEmpty);
    expect(commands, isEmpty);
  });

  // Nginx được xét riêng từng port: port nào Odoo nhận thì nginx theo, port kia
  // giữ nguyên trong nginx, vì trỏ sang port Odoo không dùng thì site chết.
  group('nginx chỉ theo port mà Odoo nhận:', () {
    /// Project, odoo.conf và nginx đang ở port cũ, trừ khi odoo.conf là [conf]
    /// (null = không có) và launch.json có [launchArgs].
    void arrangeOld(String? conf, [List<String>? launchArgs]) {
      arrange(saved: oldPorts, inOdoo: oldPorts, inNginx: oldPorts);
      conf == null ? odooConf.deleteSync() : odooConf.writeAsStringSync(conf);
      if (launchArgs != null) {
        launch.writeAsStringSync(jsonEncode({
          'configurations': [
            {'program': 'odoo-bin', 'args': launchArgs},
          ],
        }));
      }
    }

    const httpOnly = (8169, 8072);
    const lpOnly = (8069, 8172);
    final noHttpLine = l10n.odooConfPortLineMissing('http_port');
    final noLpLine =
        l10n.odooConfPortLineMissing('longpolling_port / gevent_port');

    // [inNginx] là port cũ = không ghi, không reload.
    for (final (name, conf, args, ports, message, confAfter, inNginx, shown) in [
      (
        'đổi cả hai, odoo.conf chỉ có longpolling_port',
        'longpolling_port = 8072\n',
        null,
        newPorts,
        noHttpLine,
        'longpolling_port = 8172\n',
        lpOnly,
        [nginxAt('HTTP 8069')],
      ),
      (
        'đổi cả hai, odoo.conf chỉ có http_port',
        'http_port = 8069\n',
        null,
        newPorts,
        noLpLine,
        'http_port = 8169\n',
        httpOnly,
        [nginxAt('longpolling 8072')],
      ),
      (
        'đổi HTTP port, odoo.conf không có dòng port nào',
        '[options]\n',
        null,
        httpOnly,
        noHttpLine,
        '[options]\n',
        oldPorts,
        [nginxAt('HTTP 8069')],
      ),
      (
        'đổi cả hai, launch.json giữ HTTP port khác',
        odoo(oldPorts),
        ['-c', 'odoo.conf', '--http-port=9000'],
        newPorts,
        l10n.odooPortFixedByLaunchJson(9000),
        odoo(newPorts),
        lpOnly,
        [odooAt('HTTP 9000'), nginxAt('HTTP 8069')],
      ),
      (
        'không có odoo.conf, launch.json giữ HTTP port cũ',
        null,
        ['--http-port=8069'],
        httpOnly,
        l10n.odooPortFixedByLaunchJson(8069),
        null,
        oldPorts,
        [odooAt('HTTP 8069')],
      ),
      (
        'không có odoo.conf, launch.json giữ longpolling port cũ',
        null,
        ['--gevent-port=8072'],
        lpOnly,
        l10n.odooPortFixedByLaunchJson(8072),
        null,
        oldPorts,
        [odooAt('longpolling 8072')],
      ),
      (
        'đổi cả hai, không có odoo.conf, launch.json giữ HTTP port cũ',
        null,
        ['--http-port=8069'],
        newPorts,
        l10n.odooPortFixedByLaunchJson(8069),
        null,
        lpOnly,
        [odooAt('HTTP 8069')],
      ),
      (
        'không có odoo.conf, launch.json đã ở HTTP port mới',
        null,
        ['--http-port=8169'],
        httpOnly,
        null,
        null,
        httpOnly,
        <String>[],
      ),
      (
        'không có odoo.conf lẫn launch.json',
        null,
        null,
        newPorts,
        null,
        null,
        newPorts,
        <String>[],
      ),
      (
        'dòng http_port có ghi chú ở cuối',
        'http_port = 8069 ; note\nlongpolling_port = 8072\n',
        null,
        httpOnly,
        null,
        'http_port = 8169 ; note\nlongpolling_port = 8072\n',
        httpOnly,
        <String>[],
      ),
      (
        'đổi cả hai, chỉ có dòng http_port và nó có ghi chú ở cuối',
        'http_port = 8069 ; note\n',
        null,
        newPorts,
        noLpLine,
        'http_port = 8169 ; note\n',
        httpOnly,
        [nginxAt('longpolling 8072')],
      ),
    ]) {
      testWidgets(name, (tester) async {
        arrangeOld(conf, args);
        await tester.runAsync(() async {
          await openInfo(tester);
          await edit(tester);
          await type(tester, ports);
          // Danh sách đủ, nên cũng không có lỗi nginx nào bị che.
          expect(await save(tester), [?message, l10n.saved]);
        });

        expect(odooConf.existsSync() ? odooConf.readAsStringSync() : null,
            confAfter);
        expect(nginxConf.readAsStringSync(), nginx(inNginx));
        expect(commands, inNginx == oldPorts ? isEmpty : [reload]);
        expect(warnings(tester), shown);
      });
    }

    testWidgets('odoo.conf ngoài thư mục project → không đụng nginx',
        (tester) async {
      IOOverrides.global = null;
      final shared = File(p.join(temp.path, 'shared', 'odoo.conf'))
        ..createSync(recursive: true)
        ..writeAsStringSync(odoo(oldPorts));
      IOOverrides.global = io;
      arrangeOld(null, ['-c', shared.path]);
      await tester.runAsync(() async {
        await openInfo(tester);
        await edit(tester);
        await type(tester, newPorts);
        expect(await save(tester),
            [l10n.odooConfOutsideProject(shared.path), l10n.saved]);
      });

      expect(nginxConf.readAsStringSync(), nginx(oldPorts));
      expect(commands, isEmpty);
      expect(io.writes, isEmpty);
      expect(warnings(tester), [odooAt('HTTP 8069, longpolling 8072')]);
    });

    // App không sửa file ngoài project mà nhờ user sửa tay. Port nào đã có sẵn
    // trong đó thì Odoo đã dùng, nên nginx phải theo.
    for (final (name, content, inNginx, told, shown) in [
      (
        'đã có cả hai port → nginx theo cả hai, không báo đỏ',
        utf8.encode(odoo(newPorts)),
        newPorts,
        false,
        <String>[],
      ),
      (
        'chỉ có HTTP port → nginx chỉ đổi HTTP port, vẫn báo đỏ',
        utf8.encode(odoo(httpOnly)),
        httpOnly,
        true,
        [odooAt('longpolling 8072')],
      ),
      (
        'không đọc được → không đụng nginx, vẫn báo đỏ',
        [0xff],
        oldPorts,
        true,
        [nginxAt('HTTP 8069, longpolling 8072')],
      ),
    ]) {
      testWidgets('odoo.conf ngoài thư mục project $name', (tester) async {
        IOOverrides.global = null;
        final shared = File(p.join(temp.path, 'shared', 'odoo.conf'))
          ..createSync(recursive: true)
          ..writeAsBytesSync(content);
        IOOverrides.global = io;
        arrangeOld(null, ['-c', shared.path]);
        await tester.runAsync(() async {
          await openInfo(tester);
          await edit(tester);
          await type(tester, newPorts);
          expect(await save(tester), [
            if (told) l10n.odooConfOutsideProject(shared.path),
            l10n.saved,
          ]);
        });

        expect(shared.readAsBytesSync(), content);
        expect(nginxConf.readAsStringSync(), nginx(inNginx));
        expect(commands, inNginx == oldPorts ? isEmpty : [reload]);
        expect(warnings(tester), shown);
      });
    }

    // Mọi port vừa đổi đều đã tới Odoo, nên không có gì để nhờ user sửa.
    for (final (name, content, args, ports) in [
      (
        'chỉ đổi HTTP port, conf không có dòng longpolling',
        'http_port = 8169\n',
        <String>[],
        httpOnly,
      ),
      (
        'chỉ đổi longpolling, conf không có dòng HTTP',
        'longpolling_port = 8172\n',
        <String>[],
        lpOnly,
      ),
      (
        'HTTP port cũ trong conf bị launch.json thay bằng port mới',
        odoo(lpOnly),
        ['--http-port=8169'],
        newPorts,
      ),
      (
        'longpolling cũ trong conf bị launch.json thay bằng port mới',
        odoo(httpOnly),
        ['--gevent-port=8172'],
        newPorts,
      ),
    ]) {
      testWidgets('odoo.conf ngoài thư mục project, $name → không báo đỏ',
          (tester) async {
        IOOverrides.global = null;
        final shared = File(p.join(temp.path, 'shared', 'odoo.conf'))
          ..createSync(recursive: true)
          ..writeAsStringSync(content);
        IOOverrides.global = io;
        arrangeOld(null, ['-c', shared.path, ...args]);
        await tester.runAsync(() async {
          await openInfo(tester);
          await edit(tester);
          await type(tester, ports);
          expect(await save(tester), [l10n.saved]);
        });

        expect(shared.readAsStringSync(), content);
        expect(nginxConf.readAsStringSync(), nginx(ports));
        expect(commands, [reload]);
        expect(warnings(tester), isEmpty);
      });
    }

    // Odoo không nhận longpolling port, và nginx conf không cho biết port đó.
    for (final (name, block, after, message) in [
      ('không có khối longpolling → nginx vẫn đổi HTTP port', '', 8169, null),
      (
        'có khối longpolling không rõ ràng → không ghi, báo đỏ',
        'location /longpolling/ {\n'
            '  proxy_pass http://127.0.0.1:8072;\n'
            '  proxy_pass http://127.0.0.1:8073;\n}\n',
        8069,
        contains('demo.conf'),
      ),
    ]) {
      testWidgets('đổi cả hai, odoo.conf chỉ có http_port, nginx conf $name',
          (tester) async {
        String site(int http) => 'server {\nserver_name demo.x.test;\n'
            'location / {\n  proxy_pass http://127.0.0.1:$http;\n}\n$block}\n';
        arrangeOld('http_port = 8069\n');
        nginxConf.writeAsStringSync(site(8069));
        await tester.runAsync(() async {
          await openInfo(tester);
          await edit(tester);
          await type(tester, newPorts);
          expect(await save(tester), [noLpLine, ?message, l10n.saved]);
        });

        expect(odooConf.readAsStringSync(), 'http_port = 8169\n');
        expect(nginxConf.readAsStringSync(), site(after));
        expect(commands, after == 8069 ? isEmpty : [reload]);
      });
    }

    for (final (name, conf, ports) in [
      ('HTTP port, không có dòng longpolling', 'http_port = 8069\n', httpOnly),
      ('longpolling, không có dòng HTTP', 'longpolling_port = 8072\n', lpOnly),
    ]) {
      testWidgets('chỉ đổi $name → đã xong, lưu lần nữa không reload nữa',
          (tester) async {
        arrangeOld(conf);
        await tester.runAsync(() async {
          await openInfo(tester);
          for (var i = 0; i < 2; i++) {
            await edit(tester);
            await type(tester, ports);
            expect(await save(tester), [l10n.saved]);
          }
        });

        expect(nginxConf.readAsStringSync(), nginx(ports));
        expect(commands, [reload]);
      });
    }

    testWidgets('đổi HTTP port trước (thiếu dòng), rồi mới đổi longpolling → '
        'nginx chỉ đổi longpolling', (tester) async {
      arrangeOld('longpolling_port = 8072\n');
      await tester.runAsync(() async {
        await openInfo(tester);
        await edit(tester);
        await type(tester, httpOnly);
        expect(await save(tester), [noHttpLine, l10n.saved]);
        expect(nginxConf.readAsStringSync(), nginx(oldPorts));
        expect(commands, isEmpty);

        await edit(tester);
        await type(tester, newPorts);
        // HTTP port vẫn còn dang dở nên được báo lại.
        expect(await save(tester), [noHttpLine, l10n.saved]);
      });

      expect(odooConf.readAsStringSync(), 'longpolling_port = 8172\n');
      expect(nginxConf.readAsStringSync(), nginx(lpOnly));
      expect(commands, [reload]);
    });
  });

  testWidgets('hai lần lưu chồng nhau, lần cũ xong sau cùng → không báo lệch '
      'nhầm', (tester) async {
    arrange(saved: oldPorts, inOdoo: oldPorts, inNginx: oldPorts);
    final firstReload = Completer<CommandResult>();
    const ok = CommandResult(exitCode: 0, stdout: '', stderr: '');
    NginxService.runCommand = (_, args) {
      commands.add(args);
      return commands.length == 1 ? firstReload.future : Future.value(ok);
    };
    const last = (8269, 8272);
    await tester.runAsync(() async {
      await openInfo(tester);
      await edit(tester);
      await type(tester, newPorts);
      await tester.tap(find.widgetWithText(FilledButton, l10n.save));
      await pumpUntil(
          tester, 'lần lưu đầu chờ reload', () => commands.isNotEmpty);

      await type(tester, last);
      expect(await save(tester), [l10n.saved]);
      expect(commands, hasLength(2));
      expect(warnings(tester), isEmpty);

      firstReload.complete(ok);
      // "Saved" thứ hai là của lần lưu đầu.
      await pumpUntil(tester, 'lần lưu đầu xong',
          () => find.text(l10n.saved).evaluate().isNotEmpty);
      await settle(tester);
      expect(warnings(tester), isEmpty);
    });

    expect(odooConf.readAsStringSync(), odoo(last));
    expect(nginxConf.readAsStringSync(), nginx(last));
  });

  group('file bị sửa tay trong lúc dialog đang mở:', () {
    testWidgets('thành port khác → lưu đưa về port của project', (tester) async {
      arrange(saved: newPorts, inOdoo: newPorts, inNginx: newPorts);
      await tester.runAsync(() async {
        await openInfo(tester);
        await edit(tester);
        odooConf.writeAsStringSync('workers = 2\n${odoo((9069, 8172))}');

        expect(await save(tester), [l10n.saved]);
        expect(warnings(tester), isEmpty);
      });

      expect(odooConf.readAsStringSync(), 'workers = 2\n${odoo(newPorts)}');
      expect(nginxConf.readAsStringSync(), nginx(newPorts));
    });

    testWidgets('thành port đúng → cảnh báo cũ mất, lưu không ghi hay reload gì',
        (tester) async {
      arrange(saved: newPorts, inOdoo: oldPorts, inNginx: oldPorts);
      await tester.runAsync(() async {
        await openInfo(tester);
        expect(warnings(tester), isNotEmpty);
        await edit(tester);
        odooConf.writeAsStringSync(odoo(newPorts));
        nginxConf.writeAsStringSync(nginx(newPorts));

        expect(await save(tester), [l10n.saved]);
        expect(warnings(tester), isEmpty);
      });

      expect(io.writes, isEmpty);
      expect(commands, isEmpty);
    });
  });

  group('launch.json trả lời chậm:', () {
    testWidgets('không bao giờ trả lời → dialog vẫn mở, không cảnh báo',
        (tester) async {
      arrange(saved: newPorts, inOdoo: oldPorts, inNginx: oldPorts);
      final gate = io.nextGate = Completer<void>();
      await tester.runAsync(() async {
        await openInfo(tester);
        expect(io.nextGate, isNull); // gate đang giữ lượt đọc của dialog
        expect(gate.isCompleted, isFalse);
        expect(warnings(tester), isEmpty);
        await edit(tester);
        expect(find.widgetWithText(FilledButton, l10n.save), findsOneWidget);
      });
    });

    testWidgets('trả lời khi đang nhập → cảnh báo hiện ra, phần đã nhập còn '
        'nguyên', (tester) async {
      arrange(saved: newPorts, inOdoo: oldPorts, inNginx: newPorts);
      final gate = io.nextGate = Completer<void>();
      await tester.runAsync(() async {
        await openInfo(tester);
        await edit(tester);
        await type(tester, (8269, 8272));
        expect(warnings(tester), isEmpty);

        gate.complete();
        await pumpUntil(
            tester, 'cảnh báo', () => warnings(tester).isNotEmpty);
        expect(warnings(tester), [odooAt('HTTP 8069, longpolling 8072')]);
        expect(find.widgetWithText(TextField, '8269'), findsOneWidget);
        expect(find.widgetWithText(TextField, '8272'), findsOneWidget);
      });
    });

    // Lượt đọc đầu so file với port cũ của project, nên sau khi lưu thì nó sai.
    testWidgets('trả lời sau khi đã lưu → không đè lên kết quả của lần lưu',
        (tester) async {
      arrange(saved: oldPorts, inOdoo: oldPorts, inNginx: oldPorts);
      final gate = io.nextGate = Completer<void>();
      await tester.runAsync(() async {
        await openInfo(tester);
        await edit(tester);
        await type(tester, newPorts);
        expect(await save(tester), [l10n.saved]);
        expect(warnings(tester), isEmpty);

        io.opened.clear();
        gate.complete();
        // Conf của nginx là file cuối cùng mà lượt đọc đó mở.
        await pumpUntil(tester, 'lượt đọc đầu chạy tiếp',
            () => io.opened.contains('demo.conf'));
        await settle(tester);
        expect(warnings(tester), isEmpty);
      });

      expect(odooConf.readAsStringSync(), odoo(newPorts));
      expect(nginxConf.readAsStringSync(), nginx(newPorts));
    });
  });
}
