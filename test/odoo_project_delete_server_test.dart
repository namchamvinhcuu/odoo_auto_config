// Regression test cho bug C7: xóa một project mà server của nó đang chạy thì không
// còn màn hình nào để dừng server đó. Nay server được dừng trước khi xóa.
//
// Màn hình, danh sách và thư mục là thật, trong thư mục tạm, xem
// `support/redirect_config_io.dart`; phần quản lý server là bản ghi lại.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/l10n/app_localizations.dart';
import 'package:odoo_auto_config/providers/odoo_servers_provider.dart';
import 'package:odoo_auto_config/screens/odoo_projects/odoo_projects_screen.dart';
import 'package:path/path.dart' as p;

import 'support/folders.dart';
import 'support/redirect_config_io.dart';
import 'support/widget_io.dart';

class _RecordingServers extends RunningServersNotifier {
  final stopped = <String>[];
  final gate = Completer<void>();

  @override
  Future<void> stop(String path) {
    stopped.add(path);
    return gate.future;
  }
}

void main() {
  final l10n = lookupAppLocalizations(const Locale('en'));

  late File config;
  late String demo;
  late _RecordingServers servers;

  setUp(() async {
    final created = await Directory.systemTemp.createTemp('oac_delete_');
    final temp = Directory(await created.resolveSymbolicLinks());
    addTearDown(() => temp.delete(recursive: true));
    config = File(p.join(temp.path, configFileName));
    demo = p.join(temp.path, 'demo');
    IOOverrides.global = RedirectConfigIO(temp.path)..checkRedirected();
    addTearDown(() => IOOverrides.global = null);
    servers = _RecordingServers();
    fill(demo, {'addons/work.py': 'work'});
    config.writeAsStringSync(jsonEncode({
      'settings': {'gridView': false},
      'projects': [
        {'name': 'demo', 'path': demo},
      ],
    }));
  });

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }

  Future<void> openDeleteDialog(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1600, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [runningServersProvider.overrideWith(() => servers)],
      child: const MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: Locale('en'),
        home: Scaffold(body: OdooProjectsScreen()),
      ),
    ));
    await pumpUntil(tester, 'danh sách hiện ra',
        () => find.text('demo').evaluate().isNotEmpty);
    await savesDone();
    await tester.pump();
    await tap(tester, find.byIcon(Icons.delete));
  }

  bool isListed() => config.readAsStringSync().contains(demo);

  for (final deleteFiles in [true, false]) {
    testWidgets(
        'deleting a project ${deleteFiles ? 'and its folder ' : ''}'
        'waits until its server has stopped', (tester) async {
      await tester.runAsync(() async {
        await openDeleteDialog(tester);
        if (deleteFiles) await tap(tester, find.byType(Checkbox));
        await tap(tester, find.widgetWithText(FilledButton, l10n.delete));
        await pumpUntil(
            tester, 'server được dừng', () => servers.stopped.isNotEmpty);
        // Đủ lượt I/O để một lần xóa không chờ kịp chạy.
        for (var i = 0; i < 5; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
          await savesDone();
          await tester.pump();
        }

        expect(servers.stopped, [demo]);
        expect(snapshot(demo), containsPair('addons/work.py', 'work'));
        expect(isListed(), isTrue);

        servers.gate.complete();
        await pumpUntil(tester, 'project được xóa', () => !isListed());
      });

      expect(Directory(demo).existsSync(), !deleteFiles);
      expect(servers.stopped, [demo]);
    });
  }

  testWidgets('a deletion that is not confirmed stops nothing', (tester) async {
    await tester.runAsync(() async {
      await openDeleteDialog(tester);
      await tap(
          tester,
          find.descendant(
              of: find.byType(AlertDialog), matching: find.byIcon(Icons.close)));
      await savesDone();
    });

    expect(find.byType(AlertDialog), findsNothing);
    expect(servers.stopped, isEmpty);
    expect(isListed(), isTrue);
  });
}
