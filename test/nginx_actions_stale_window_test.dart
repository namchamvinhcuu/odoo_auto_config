// Regression test cho phần còn lại của bug A2 ở hai màn hình danh sách:
// - Gỡ nginx và đổi port dùng subdomain mà cửa sổ cũ đang giữ, nên đụng nhầm conf
//   và bỏ quên conf mà cửa sổ khác vừa liên kết. Cài nginx cũng vậy: nó dùng port
//   cũ và ghi đè liên kết của cửa sổ khác.
// - Dialog thông tin coi một lần lưu lỗi như đã lưu, nên lần lưu sau không gửi lại
//   phần thay đổi đó.
// Cũng ở đây: mục không có path (config sửa tay) không được coi là một mục khác
// cũng không có path.
//
// Màn hình, provider và file đều là thật, trong thư mục tạm, xem
// `support/redirect_config_io.dart`. Mọi lệnh của `NginxService` là bản giả, và
// `launch.json` không trả lời lúc dialog mở, nên không có gì hỏi docker thật.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/l10n/app_localizations.dart';
import 'package:odoo_auto_config/models/command_result.dart';
import 'package:odoo_auto_config/models/project_info.dart';
import 'package:odoo_auto_config/screens/odoo_projects/odoo_projects_screen.dart';
import 'package:odoo_auto_config/screens/odoo_projects/project_info_dialog.dart';
import 'package:odoo_auto_config/screens/other_projects/other_projects_screen.dart';
import 'package:odoo_auto_config/services/nginx_service.dart';
import 'package:odoo_auto_config/services/storage_service.dart';
import 'package:odoo_auto_config/templates/nginx_templates.dart';
import 'package:odoo_auto_config/widgets/nginx_setup_dialog.dart';
import 'package:path/path.dart' as p;

import 'support/mapped_config_io.dart';
import 'support/redirect_config_io.dart';
import 'support/widget_io.dart';

/// File config không đọc được.
class _UnreadableFile extends ObservedFile {
  _UnreadableFile(super.real);

  static const error = FileSystemException('denied');

  @override
  Future<Uint8List> readAsBytes() async => throw error;
}

void main() {
  final l10n = lookupAppLocalizations(const Locale('en'));

  late Directory temp;
  late File config;
  late File odooConf;

  /// Conf `first`, mà test liên kết.
  late File firstConf;
  late MappedConfigIO io;
  late List<List<String>> commands;

  /// Số lần ghi config sắp tới sẽ lỗi.
  late int failingWrites;

  String odooPorts(int http, int longpolling) =>
      'http_port = $http\nlongpolling_port = $longpolling\n';

  setUp(() async {
    final created = await Directory.systemTemp.createTemp('oac_stale_nginx_');
    temp = Directory(await created.resolveSymbolicLinks());
    addTearDown(() => temp.delete(recursive: true));
    config = File(p.join(temp.path, configFileName));
    final demo = Directory(p.join(temp.path, 'demo'))..createSync();
    odooConf = File(p.join(demo.path, 'odoo.conf'))
      ..writeAsStringSync(odooPorts(8069, 8072));
    firstConf = File(p.join(temp.path, 'conf.d', 'first.conf'));
    Directory(p.join(temp.path, 'conf.d')).createSync();
    for (final name in ['first', 'second']) {
      // Đúng nội dung app tự ghi, nên gỡ thì conf bị xóa hẳn. Port 3000 là port
      // của workspace; đổi port project thì app đọc port cũ từ chính conf.
      File(p.join(temp.path, 'conf.d', '$name.conf')).writeAsStringSync(
          NginxTemplates.odooConf(
              domain: '$name.x.test', httpPort: 3000, longpollingPort: 8072));
    }
    File(p.join(temp.path, 'hosts')).writeAsStringSync('127.0.0.1 localhost\n');

    failingWrites = 0;
    io = MappedConfigIO(temp.path, nginxSystemFiles)
      ..checkRedirected()
      ..launchJsonHangs = true
      ..wrapTemp = (real) => ObservedFile(real, onWrite: (_, _) async {
            if (failingWrites == 0) return;
            failingWrites--;
            throw const FileSystemException('disk full');
          });
    commands = [];
    final original = NginxService.runCommand;
    addTearDown(() => NginxService.runCommand = original);
    NginxService.runCommand = (_, args) async {
      commands.add(args);
      return const CommandResult(exitCode: 0, stdout: '', stderr: '');
    };
    // Báo cáo config hỏng là static, nên không được rơi sang test sau.
    addTearDown(StorageService.resetUnreadableConfig);
    IOOverrides.global = io;
    addTearDown(() => IOOverrides.global = null);
  });

  Map<String, Object?> entry(String? subdomain) => {
        'name': 'demo',
        'path': p.join(temp.path, 'demo'),
        'type': 'Go',
        'httpPort': 8069,
        'longpollingPort': 8072,
        'port': 3000,
        'nginxSubdomain': ?subdomain,
      };

  void write(String key, List<Map<String, Object?>> entries) =>
      config.writeAsStringSync(jsonEncode({
        'settings': {
          'gridView': false,
          'nginx': {
            'confDir': p.join(temp.path, 'conf.d'),
            'domainSuffix': '.x.test',
            'containerName': 'nginx-test',
          },
        },
        key: entries,
      }));

  Map<String, dynamic> saved(String key) =>
      (((jsonDecode(config.readAsStringSync()) as Map)[key]) as List).single
          as Map<String, dynamic>;

  /// Conf mà `NginxService.parseOdooPorts` đọc được port.
  String linkableConf(int http, int longpolling) =>
      'location / {\n  proxy_pass http://127.0.0.1:$http;\n}\n'
      'location /longpolling/ {\n'
      '  proxy_pass http://127.0.0.1:$longpolling;\n}\n';

  /// Các conf còn lại, theo tên, cùng nội dung.
  Map<String, String> confFiles() {
    final global = IOOverrides.current;
    IOOverrides.global = null;
    try {
      return {
        for (final file in Directory(p.join(temp.path, 'conf.d')).listSync())
          p.basenameWithoutExtension(file.path):
              (file as File).readAsStringSync(),
      };
    } finally {
      IOOverrides.global = global;
    }
  }

  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await settle(tester);
  }

  Future<void> open(WidgetTester tester, Widget screen,
      {String name = 'demo'}) async {
    tester.view.physicalSize = const Size(1600, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('en'),
        home: Scaffold(body: screen),
      ),
    ));
    await pumpUntil(tester, 'danh sách hiện ra',
        () => find.text(name).evaluate().isNotEmpty);
    await savesDone();
    await tester.pump();
  }

  final dialog = find.byType(ProjectInfoDialog);
  Finder inDialog(Finder finder) =>
      find.descendant(of: dialog, matching: finder);

  /// [finder] trong dòng của mục tên [name].
  Finder inRow(String name, Finder finder) => find.descendant(
      of: find.ancestor(of: find.text(name), matching: find.byType(Card)),
      matching: finder);

  Future<void> openInfo(WidgetTester tester, {String name = 'demo'}) async {
    io.launchJsonAsked = false;
    await tap(tester, inRow(name, find.byIcon(Icons.info_outline)));
    // Chờ cả lúc dialog bị giữ lại ở launch.json, xem `launchJsonAsked`.
    await pumpUntil(tester, 'dialog thông tin',
        () => dialog.evaluate().isNotEmpty && io.launchJsonAsked);
    await settle(tester);
  }

  /// Bật chế độ sửa rồi điền [port] vào ô HTTP port, nếu có, và bấm Save.
  Future<void> saveInfo(WidgetTester tester, {String? port}) async {
    io.launchJsonHangs = false; // từ đây dialog không hỏi docker nữa
    await tap(tester, inDialog(find.byIcon(Icons.edit)));
    if (port != null) {
      await tester.enterText(find.widgetWithText(TextField, '8069'), port);
    }
    await tap(tester, find.widgetWithText(FilledButton, l10n.save));
    await pumpUntil(tester, 'lưu xong',
        () => find.text(l10n.saved).evaluate().isNotEmpty);
  }

  Future<void> snackBar(WidgetTester tester, String text) => pumpUntil(
      tester,
      'SnackBar "$text"',
      () => find
          .descendant(of: find.byType(SnackBar), matching: find.text(text))
          .evaluate()
          .isNotEmpty);

  Future<void> redSnackBar(WidgetTester tester, String text) async {
    await snackBar(tester, text);
    expect(tester.widget<SnackBar>(find.byType(SnackBar)).backgroundColor,
        Colors.red);
  }

  /// Mở màn hình và dialog cài nginx.
  Future<void> openSetup(WidgetTester tester, String key) async {
    if (key == 'projects') {
      await open(tester, const OdooProjectsScreen());
      await openInfo(tester);
      await tap(tester, inDialog(find.text(l10n.nginxSetup)));
    } else {
      await open(tester, const OtherProjectsScreen());
      await tap(tester, find.byTooltip(l10n.nginxSetup));
    }
    await pumpUntil(tester, 'dialog nginx',
        () => find.byType(NginxSetupDialog).evaluate().isNotEmpty);
    await settle(tester);
    io.launchJsonHangs = false; // từ đây không còn gì hỏi docker nữa
  }

  /// Liên kết conf `first` có sẵn, hoặc tạo conf `demo`.
  Future<void> finishSetup(WidgetTester tester, {required bool link}) => tap(
      tester,
      find.descendant(
          of: find.byType(NginxSetupDialog),
          matching: link ? find.text('first') : find.byType(FilledButton)));

  /// Mở màn hình và bấm nút gỡ nginx, tới bước xác nhận.
  Future<void> openRemoval(WidgetTester tester, String key,
      {String name = 'demo'}) async {
    if (key == 'projects') {
      await open(tester, const OdooProjectsScreen(), name: name);
      await openInfo(tester, name: name);
      await tap(tester, inDialog(find.text(l10n.nginxRemove)));
    } else {
      await open(tester, const OtherProjectsScreen(), name: name);
      await tap(tester, inRow(name, find.byTooltip(l10n.nginxRemove)));
    }
  }

  Finder confirmRemoval() =>
      find.widgetWithText(FilledButton, l10n.nginxRemove);

  for (final key in ['projects', 'workspaces']) {
    group('$key: removing nginx in a stale window', () {
      testWidgets('removes the conf another window linked', (tester) async {
        write(key, [entry('first')]);
        await tester.runAsync(() async {
          await openRemoval(tester, key);
          write(key, [entry('second')]);
          await tap(tester, confirmRemoval());
          await snackBar(tester, l10n.nginxRemoveSuccess('second.x.test'));
        });

        expect(confFiles().keys, ['first']);
        expect(saved(key)['nginxSubdomain'], isNull);
      });

      testWidgets('says that another window removed the entry', (tester) async {
        write(key, [entry('first')]);
        late String before;
        await tester.runAsync(() async {
          await openRemoval(tester, key);
          write(key, []);
          before = config.readAsStringSync();
          await tap(tester, confirmRemoval());
          await snackBar(tester, l10n.entryMissing);
        });

        expect(confFiles().keys, unorderedEquals(['first', 'second']));
        expect(commands, isEmpty);
        expect(config.readAsStringSync(), before);
        expect(find.text('demo'), findsNothing);
      });

      testWidgets('leaves nginx alone when another window removed the link',
          (tester) async {
        write(key, [entry('first')]);
        await tester.runAsync(() async {
          await openRemoval(tester, key);
          // Conf cùng tên có thể đã thuộc về một project khác.
          write(key, [entry(null)]);
          await tap(tester, confirmRemoval());
          await snackBar(tester, l10n.nginxRemoveSuccess('first.x.test'));
        });

        expect(confFiles().keys, unorderedEquals(['first', 'second']));
        expect(commands, isEmpty);
        expect(saved(key)['nginxSubdomain'], isNull);
      });
    });

    testWidgets('$key: removing nginx of an entry without a path keeps the conf '
        'of another one', (tester) async {
      io.allowRelative = true;
      write(key, [
        {'name': 'aaa', 'type': 'Go', 'nginxSubdomain': 'first'},
        {'name': 'bbb', 'type': 'Go', 'nginxSubdomain': 'second'},
      ]);
      final confs = confFiles();
      final before = config.readAsStringSync();
      await tester.runAsync(() async {
        await openRemoval(tester, key, name: 'bbb');
        expect(find.text(l10n.nginxConfirmRemove('bbb')), findsOneWidget);
        await tap(tester, confirmRemoval());
        await pumpUntil(tester, 'SnackBar',
            () => find.byType(SnackBar).evaluate().isNotEmpty);
        await savesDone();
      });

      expect(
          find.descendant(
              of: find.byType(SnackBar), matching: find.text(l10n.entryMissing)),
          findsOneWidget);
      expect(confFiles(), confs);
      expect(commands, isEmpty);
      expect(config.readAsStringSync(), before);
    });

    group('$key: changing the port in a stale window', () {
      /// Đổi port trong khi cửa sổ khác đổi liên kết nginx thành [linked].
      Future<void> changePort(WidgetTester tester, String? linked) async {
        write(key, [entry('first')]);
        await tester.runAsync(() async {
          if (key == 'projects') {
            await open(tester, const OdooProjectsScreen());
            await openInfo(tester);
            write(key, [entry(linked)]);
            await saveInfo(tester, port: '8169');
          } else {
            await open(tester, const OtherProjectsScreen());
            await tap(tester, find.byIcon(Icons.edit));
            write(key, [entry(linked)]);
            await tester.enterText(
                find.widgetWithText(TextField, l10n.wsPort), '8169');
            await tap(tester, find.widgetWithText(FilledButton, l10n.save));
            for (var i = 0; i < 5; i++) {
              await Future<void>.delayed(const Duration(milliseconds: 20));
              await savesDone();
            }
          }
          if (linked != null) {
            await pumpUntil(tester, 'nginx reload', () => commands.isNotEmpty);
          }
          await settle(tester);
        });

        final port = key == 'projects' ? 'httpPort' : 'port';
        expect(saved(key), containsPair(port, 8169));
        expect(saved(key)['nginxSubdomain'], linked);
      }

      testWidgets('updates the conf another window linked', (tester) async {
        final before = confFiles();
        await changePort(tester, 'second');

        expect(confFiles(), {
          'first': before['first'],
          'second': allOf(contains(':8169'), isNot(contains(':3000'))),
        });
      });

      testWidgets('writes no conf when another window removed the link',
          (tester) async {
        final before = confFiles();
        await changePort(tester, null);

        expect(confFiles(), before);
        expect(commands, isEmpty);
      });
    });
  }

  for (final key in ['projects', 'workspaces']) {
    group('$key: setting up nginx in a stale window', () {
      /// Cài nginx trong khi cửa sổ khác lưu [theirs], hoặc khi lần đọc config kế
      /// tiếp bị lỗi: phải báo [message] và không đổi gì cả.
      Future<void> expectRefused(WidgetTester tester,
          {required bool link,
          required List<Map<String, Object?>> theirs,
          required String message,
          bool failNextRead = false}) async {
        // Port khác với project: liên kết nó thì odoo.conf bị sửa.
        firstConf.writeAsStringSync(linkableConf(8269, 8272));
        final confs = confFiles();
        write(key, [entry(null)]);
        late String before;
        await tester.runAsync(() async {
          await openSetup(tester, key);
          write(key, theirs);
          before = config.readAsStringSync();
          if (failNextRead) {
            // Chỉ một lần: lỗi mãi thì các bước sau cũng dừng với cùng thông báo.
            io.wrapConfig = (real) {
              io.wrapConfig = null;
              return _UnreadableFile(real);
            };
          }
          await finishSetup(tester, link: link);
          await redSnackBar(tester, message);
          for (var i = 0; i < 5; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 20));
            await savesDone();
          }
        });

        expect(confFiles(), confs);
        expect(commands, isEmpty);
        expect(config.readAsStringSync(), before);
        expect(odooConf.readAsStringSync(), odooPorts(8069, 8072));
      }

      for (final link in [false, true]) {
        final action = link ? 'linking' : 'creating';

        testWidgets('$action a conf keeps the link another window made',
            (tester) => expectRefused(tester,
                link: link,
                theirs: [entry('second')],
                message: l10n.nginxAlreadyLinked('second')));

        // Liên kết một workspace chỉ lưu config, việc mà patchEntry đã từ chối;
        // xem projects_nginx_setup_remove_warning_test.dart.
        if (link && key == 'workspaces') continue;
        testWidgets(
            '$action a conf for an entry another window removed does nothing',
            (tester) => expectRefused(tester,
                link: link, theirs: [], message: l10n.entryMissing));
      }

      testWidgets('creating a conf does nothing when reloading the list fails',
          (tester) => expectRefused(tester,
              link: false,
              theirs: [entry(null)],
              failNextRead: true,
              message: l10n.nginxFailed('${_UnreadableFile.error}')));

      testWidgets('creating a conf uses the ports another window saved',
          (tester) async {
        final theirs = {
          ...entry(null),
          'httpPort': 9069,
          'longpollingPort': 9072,
          'port': 3500,
        };
        write(key, [entry(null)]);
        await tester.runAsync(() async {
          await openSetup(tester, key);
          write(key, [theirs]);
          await finishSetup(tester, link: false);
          await pumpUntil(tester, 'nginx được lưu',
              () => saved(key)['nginxSubdomain'] != null);
          await savesDone();
          await settle(tester);
        });

        expect(
            confFiles()['demo'],
            key == 'projects'
                ? allOf(contains(':9069;'), contains(':9072;'),
                    isNot(contains(':80')))
                : allOf(contains(':3500;'), isNot(contains(':3000'))));
        expect(saved(key), {...theirs, 'nginxSubdomain': 'demo'});
      });
    });
  }

  testWidgets('workspaces: a port typed in the nginx dialog wins over the one '
      'another window saved', (tester) async {
    const key = 'workspaces';
    write(key, [entry(null)]);
    final theirs = {...entry(null), 'port': 3500};
    await tester.runAsync(() async {
      await openSetup(tester, key);
      write(key, [theirs]);
      await tester.enterText(
          find.descendant(
              of: find.byType(NginxSetupDialog),
              matching: find.widgetWithText(TextField, l10n.wsPort)),
          '4000');
      await tester.pump();
      await finishSetup(tester, link: false);
      await pumpUntil(tester, 'nginx được lưu',
          () => saved(key)['nginxSubdomain'] != null);
      await savesDone();
      await settle(tester);
    });

    expect(confFiles()['demo'],
        allOf(contains(':4000;'), isNot(contains(':3'))));
    expect(saved(key), {...theirs, 'port': 4000, 'nginxSubdomain': 'demo'});
  });

  testWidgets('projects: linking a conf in a stale window saves its ports over '
      'those another window saved', (tester) async {
    const key = 'projects';
    // Đúng các port mà cửa sổ cũ đang giữ, nên với nó thì không có gì đổi.
    firstConf.writeAsStringSync(linkableConf(8069, 8072));
    final confs = confFiles();
    write(key, [entry(null)]);
    await tester.runAsync(() async {
      await openSetup(tester, key);
      write(key, [
        {...entry(null), 'httpPort': 9069, 'longpollingPort': 9072},
      ]);
      odooConf.writeAsStringSync(odooPorts(9069, 9072));
      await finishSetup(tester, link: true);
      await snackBar(tester, l10n.nginxLinked('first.x.test'));
    });

    expect(saved(key), entry('first'));
    expect(odooConf.readAsStringSync(), odooPorts(8069, 8072));
    expect(confFiles(), confs);
  });

  testWidgets('projects: changing one port keeps the other one another window '
      'saved', (tester) async {
    const key = 'projects';
    write(key, [entry('first')]);
    final theirs = {...entry('first'), 'longpollingPort': 9072};
    await tester.runAsync(() async {
      await open(tester, const OdooProjectsScreen());
      await openInfo(tester);
      write(key, [theirs]);
      odooConf.writeAsStringSync(odooPorts(8069, 9072));
      await saveInfo(tester, port: '8100');
    });

    expect(saved(key), {...theirs, 'httpPort': 8100});
    expect(odooConf.readAsStringSync(), odooPorts(8100, 9072));
    expect(
        confFiles()['first'],
        NginxTemplates.odooConf(
            domain: 'first.x.test', httpPort: 8100, longpollingPort: 9072));
  });

  // Config hỏng đọc ra danh sách trống; đó không phải là "cửa sổ khác đã xóa".
  testWidgets('projects: removing nginx says that the config is unreadable',
      (tester) async {
    write('projects', [entry('first')]);
    final confs = confFiles();
    await tester.runAsync(() async {
      await openRemoval(tester, 'projects');
      config.writeAsStringSync('{ hỏng');
      await tap(tester, confirmRemoval());
      await redSnackBar(tester, l10n.entryConfigUnreadable);
    });

    expect(confFiles(), confs);
    expect(commands, isEmpty);
    expect(config.readAsStringSync(), '{ hỏng');
  });

  group('project info dialog after a save that failed', () {
    const key = 'projects';

    ProjectInfoDialog info(WidgetTester tester) => tester.widget(dialog);

    /// Chạy [action] trong lúc [failures] lần ghi config bị lỗi, rồi chờ các lần
    /// lưu của nó. Trả về số lỗi đã ném ra.
    Future<int> failSaves(WidgetTester tester, int failures,
        void Function() action) async {
      final errors = <Object>[];
      failingWrites = failures;
      runZonedGuarded(action, (error, _) => errors.add(error));
      for (var i = 0; i < 5; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        await savesDone();
      }
      await settle(tester);
      expect(failingWrites, 0);
      expect(errors, everyElement(isA<FileSystemException>()));
      return errors.length;
    }

    /// Mở dialog, rồi chọn database `my_db` mà không lưu được.
    Future<void> failDatabaseSave(WidgetTester tester) async {
      write(key, [entry(null)]);
      await open(tester, const OdooProjectsScreen());
      await openInfo(tester);
      expect(
          await failSaves(tester, 1, () => info(tester).onDbChanged('my_db')),
          1);
      expect(saved(key)['dbName'], isNull);
    }

    testWidgets('choosing the same database again saves it', (tester) async {
      await tester.runAsync(() async {
        await failDatabaseSave(tester);
        await failSaves(tester, 0, () => info(tester).onDbChanged('my_db'));
      });

      expect(saved(key)['dbName'], 'my_db');
    });

    testWidgets('the Save button saves the database too', (tester) async {
      await tester.runAsync(() async {
        await failDatabaseSave(tester);
        await saveInfo(tester);
      });

      expect(saved(key)['dbName'], 'my_db');
    });

    /// Lưu tên và port mới, rồi chọn database ngay khi lần lưu đó đang chạy.
    void saveAll(WidgetTester tester) {
      final shown = info(tester);
      unawaited(shown.onSaved(ProjectInfo.fromJson({
        ...shown.project.toJson(),
        'name': 'renamed',
        'httpPort': 8169,
        'longpollingPort': 8172,
      })));
      shown.onDbChanged('my_db');
    }

    testWidgets('the database save queued behind it saves the ports too',
        (tester) async {
      write(key, [entry(null)]);
      await tester.runAsync(() async {
        await open(tester, const OdooProjectsScreen());
        await openInfo(tester);
        expect(await failSaves(tester, 1, () => saveAll(tester)), 1);
      });

      expect(
          saved(key),
          allOf(
            containsPair('name', 'renamed'),
            containsPair('httpPort', 8169),
            containsPair('longpollingPort', 8172),
            containsPair('dbName', 'my_db'),
          ));
    });

    testWidgets('nginx setup uses the ports in the config', (tester) async {
      write(key, [entry(null)]);
      await tester.runAsync(() async {
        await open(tester, const OdooProjectsScreen());
        await openInfo(tester);
        expect(await failSaves(tester, 2, () => saveAll(tester)), 2);

        await tap(tester, inDialog(find.text(l10n.setupNginx)));
        final submit = find.descendant(
            of: find.byType(AlertDialog), matching: find.byType(FilledButton));
        await pumpUntil(
            tester, 'dialog nginx', () => submit.evaluate().isNotEmpty);
        await tap(tester, submit);
        await pumpUntil(tester, 'nginx được lưu',
            () => saved(key)['nginxSubdomain'] != null);
        await savesDone();
        await settle(tester);
      });

      expect(confFiles()['demo'],
          allOf(contains(':8069'), contains(':8072'), isNot(contains(':81'))));
      expect(saved(key), {...entry(null), 'nginxSubdomain': 'demo'});
    });

    testWidgets('nginx removal names the project in the config', (tester) async {
      write(key, [entry('first')]);
      await tester.runAsync(() async {
        await open(tester, const OdooProjectsScreen());
        await openInfo(tester);
        expect(await failSaves(tester, 2, () => saveAll(tester)), 2);

        await tap(tester, inDialog(find.text(l10n.nginxRemove)));
        expect(find.text(l10n.nginxConfirmRemove('demo')), findsOneWidget);
        await tap(tester, confirmRemoval());
        await snackBar(tester, l10n.nginxRemoveSuccess('first.x.test'));
      });

      expect(saved(key), {...entry(null), 'nginxSubdomain': null});
    });
  });
}
