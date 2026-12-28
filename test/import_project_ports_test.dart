// Regression test cho bug A16: Import project đọc port ở dòng comment của odoo.conf,
// và giữ port của thư mục chọn trước khi chọn một thư mục khác.
//
// Config của app được chuyển sang thư mục tạm; hộp thoại chọn thư mục là bản giả.

import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/l10n/app_localizations.dart';
import 'package:odoo_auto_config/screens/odoo_projects/import_project_dialog.dart';
import 'package:path/path.dart' as p;

import 'support/fake_folder_picker.dart';
import 'support/folders.dart';
import 'support/redirect_config_io.dart';
import 'support/widget_io.dart';

void main() {
  final l10n = lookupAppLocalizations(const Locale('en'));
  final note = find.text(l10n.portsAutoDetected);

  late String temp;

  setUp(() async {
    final created = await Directory.systemTemp.createTemp('oac_import_ports_');
    addTearDown(() => created.delete(recursive: true));
    temp = await created.resolveSymbolicLinks();
    // Port lớn nhất đang dùng là 8101, nên app gợi ý 8102 và 8103.
    fill(temp, {
      configFileName: jsonEncode({
        'projects': [
          {
            'name': 'old',
            'path': '/old',
            'httpPort': 8100,
            'longpollingPort': 8101,
          },
        ],
      }),
      'commented/odoo.conf': '; http_port = 1\n#longpolling_port = 2\n'
          'http_port = 8500\nlongpolling_port = 8501\n',
      'plain/odoo.conf': 'http_port = 8700\nlongpolling_port = 8701\n',
      'bare/README': '',
      'http_only/odoo.conf': 'http_port = 8600\n',
      'broken/.vscode/launch.json': jsonEncode({
        'configurations': [
          {
            'program': 'odoo-bin',
            'args': ['-c', 'missing.conf'],
          },
        ],
      }),
    });
    IOOverrides.global = RedirectConfigIO(temp)..checkRedirected();
    addTearDown(() => IOOverrides.global = null);
  });

  String text(WidgetTester tester, String label) => tester
      .widget<TextField>(find.widgetWithText(TextField, label))
      .controller!
      .text;

  Future<void> expectPorts(
          WidgetTester tester, String http, String longpolling) =>
      pumpUntil(
          tester,
          'port $http / $longpolling',
          () =>
              text(tester, l10n.httpPort) == http &&
              text(tester, l10n.longpollingPort) == longpolling);

  Future<void> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1400, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: Locale('en'),
      home: Scaffold(body: ImportProjectDialog()),
    ));
    await expectPorts(tester, '8102', '8103');
  }

  Future<void> pick(WidgetTester tester, String folder) async {
    FilePicker.platform = FakeFolderPicker(p.join(temp, folder));
    await tester.tap(find.byIcon(Icons.folder_open));
    await pumpUntil(tester, 'chọn $folder',
        () => text(tester, l10n.projectName) == folder);
  }

  testWidgets('reads the real port lines below commented ones', (tester) async {
    await tester.runAsync(() async {
      await open(tester);
      await pick(tester, 'commented');
      await expectPorts(tester, '8500', '8501');
    });
    await tester.pump();
    expect(note, findsOneWidget);
  });

  for (final (name, folder, http, detected) in [
    ('without a conf', 'bare', '8102', findsNothing),
    ('whose conf has only one port', 'http_only', '8600', findsOneWidget),
  ]) {
    testWidgets('a second folder $name does not keep the ports of the first',
        (tester) async {
      await tester.runAsync(() async {
        await open(tester);
        await pick(tester, 'plain');
        await expectPorts(tester, '8700', '8701');
        await pick(tester, folder);
        await expectPorts(tester, http, '8103');
      });
      await tester.pump();
      expect(note, detected);
    });
  }

  testWidgets('says that the conf cannot be read', (tester) async {
    await tester.runAsync(() async {
      await open(tester);
      await pick(tester, 'broken');
      await pumpUntil(tester, 'thông báo',
          () => find.byType(SnackBar).evaluate().isNotEmpty);
    });
    expect(find.textContaining(p.join(temp, 'broken', 'missing.conf')),
        findsOneWidget);
    expect(text(tester, l10n.httpPort), '8102');
    expect(note, findsNothing);
  });
}
