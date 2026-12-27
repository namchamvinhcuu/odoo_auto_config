// Regression test cho bug C11, phần giao diện: dialog tạo project nginx từ chối thư
// mục đang dùng và tên không phải tên thư mục, và thử lại được sau khi mkcert lỗi.
//
// `mkcert` là bản giả, kể cả lệnh dò `-version` lúc mở dialog.

import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/constants/app_constants.dart';
import 'package:odoo_auto_config/l10n/app_localizations.dart';
import 'package:odoo_auto_config/models/command_result.dart';
import 'package:odoo_auto_config/screens/settings/nginx_init_dialog.dart';
import 'package:odoo_auto_config/services/nginx_service.dart';
import 'package:path/path.dart' as p;

import 'support/fake_folder_picker.dart';
import 'support/folders.dart';
import 'support/widget_io.dart';

void main() {
  final l10n = lookupAppLocalizations(const Locale('en'));

  late String temp;
  late String root;
  late bool certFails;

  /// Các tên mà mkcert được yêu cầu ký; null = chưa gọi.
  late List<String>? certNames;
  late List<(String, String)> created;

  setUp(() async {
    final folder = await Directory.systemTemp.createTemp('oac_nginx_init_');
    addTearDown(() => folder.delete(recursive: true));
    temp = await folder.resolveSymbolicLinks();
    root = p.join(temp, 'nginx');
    certFails = false;
    created = [];
    final original = NginxService.runCommand;
    addTearDown(() => NginxService.runCommand = original);
    certNames = null;
    NginxService.runCommand = (_, args) async {
      if (args.contains('-cert-file')) {
        // Các tên đứng sau `-cert-file <file> -key-file <file>`.
        certNames = args.skip(4).toList();
        if (certFails) {
          return const CommandResult(exitCode: 1, stdout: '', stderr: 'no CA');
        }
      }
      return const CommandResult(exitCode: 0, stdout: '', stderr: '');
    };
  });

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }

  final button = find.widgetWithText(FilledButton, l10n.nginxInitCreate);

  Future<void> create(WidgetTester tester,
      {String name = 'nginx', String domain = 'x.test'}) async {
    FilePicker.platform = FakeFolderPicker(temp);
    tester.view.physicalSize = const Size(1400, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('en'),
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => AppDialog.show(
                context: context,
                builder: (_) => NginxInitDialog(
                    onCreated: (dir, domain) => created.add((dir, domain)))),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tap(tester, find.text('open'));
    await pumpUntil(tester, 'form', () => button.evaluate().isNotEmpty);
    await tap(tester, find.byIcon(Icons.folder_open));
    await tester.enterText(find.widgetWithText(TextField, 'nginx'), name);
    await tester.enterText(
        find.widgetWithText(TextField, l10n.nginxInitDomain), domain);
    await tester.pump();
    await tap(tester, button);
  }

  Future<void> log(WidgetTester tester, String text) => pumpUntil(tester,
      'log "$text"', () => find.textContaining(text).evaluate().isNotEmpty);

  void expectNotCreated(WidgetTester tester) {
    expect(created, isEmpty);
    expect(find.text(l10n.nginxInitSuccess(root)), findsNothing);
    expect(tester.widget<FilledButton>(button).onPressed, isNotNull);
  }

  testWidgets('an existing project is refused, with a hint to import it',
      (tester) async {
    final before = fill(root, {'nginx.conf': '# mine\n', 'conf.d/a.conf': 'a'});
    await tester.runAsync(() async {
      await create(tester);
      await log(tester, '[ERROR] ${l10n.folderTaken(root)}');
    });

    expect(find.text(l10n.folderTakenUse(l10n.nginxImport)), findsOneWidget);
    expect(snapshot(root), before);
    expectNotCreated(tester);
  });

  // Tên thứ hai trông như một thư mục chưa có, cho tới khi có `missing`.
  for (final name in ['..', 'missing/../nginx']) {
    testWidgets('the name "$name" is refused before anything is written',
        (tester) async {
      fill(root, {'nginx.conf': '# mine\n', 'conf.d/a.conf': 'a'});
      final before = snapshot(temp);
      await tester.runAsync(() async {
        await create(tester, name: name);
        await log(tester, '[ERROR] ${l10n.folderNameInvalid}');
      });

      expect(snapshot(temp), before);
      expectNotCreated(tester);
    });
  }

  testWidgets('a retry works after a mkcert failure', (tester) async {
    certFails = true;
    await tester.runAsync(() async {
      await create(tester);
      await log(tester, '[ERROR] Exception: mkcert failed: no CA');
      expectNotCreated(tester);
      expect(snapshot(temp), isEmpty);

      certFails = false;
      await tap(tester, button);
      await log(tester, l10n.nginxInitSuccess(root));
    });

    expect(created, [(p.join(root, 'conf.d'), 'x.test')]);
    expect(snapshot(root), contains('nginx.conf'));
  });

  // Ô suffix ở Settings có dấu chấm đầu, nên người dùng cũng gõ nó ở đây.
  for (final typed in ['.example.test', '..example.test', ' .example.test ']) {
    testWidgets('the domain "$typed" is used without its leading dots',
        (tester) async {
      await tester.runAsync(() async {
        await create(tester, domain: typed);
        await log(tester, l10n.nginxInitSuccess(root));
      });

      expect(created, [(p.join(root, 'conf.d'), 'example.test')]);
      expect(certNames?.take(2), ['example.test', '*.example.test']);
    });
  }

  for (final typed in ['.', ' .. ']) {
    testWidgets('the domain "$typed" cannot be submitted', (tester) async {
      await tester.runAsync(() => create(tester, domain: typed));

      expect(tester.widget<FilledButton>(button).onPressed, isNull);
      expect(certNames, isNull);
      expect(created, isEmpty);
      expect(snapshot(temp), isEmpty);
    });
  }
}
