// Regression test cho bug A2 (cài đặt nginx): lưu một ô ở tab Nginx ghi lại cả ba
// giá trị mà form đã đọc từ trước, nên xóa mất những gì cửa sổ khác vừa đổi.
//
// Config nằm trong thư mục tạm, xem `support/redirect_config_io.dart`. File docker
// bị chặn nên tab không hỏi docker thật; nó chỉ dò port 80/443 bằng `lsof`.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/l10n/app_localizations.dart';
import 'package:odoo_auto_config/screens/settings/nginx_init_dialog.dart';
import 'package:odoo_auto_config/screens/settings/nginx_tab.dart';
import 'package:odoo_auto_config/services/nginx_service.dart';
import 'package:path/path.dart' as p;

import 'support/fake_folder_picker.dart';
import 'support/redirect_config_io.dart';
import 'support/widget_io.dart';

void main() {
  final l10n = lookupAppLocalizations(const Locale('en'));

  late Directory temp;
  late File config;
  late String confDir;

  setUp(() async {
    final created = await Directory.systemTemp.createTemp('oac_nginx_tab_');
    temp = Directory(await created.resolveSymbolicLinks());
    addTearDown(() => temp.delete(recursive: true));
    config = File(p.join(temp.path, configFileName));
    confDir = p.join(temp.path, 'nginx', 'conf.d');
    await Directory(confDir).create(recursive: true);
    IOOverrides.global = RedirectConfigIO(temp.path)..checkRedirected();
    addTearDown(() => IOOverrides.global = null);
  });

  void write(Object? nginx) => config.writeAsStringSync(jsonEncode({
        'settings': {'locale': 'vi', 'nginx': nginx},
      }));

  void expectSaved(Map<String, Object?> nginx) =>
      expect(jsonDecode(config.readAsStringSync()), {
        'settings': {'locale': 'vi', 'nginx': nginx},
      });

  group('NginxService.saveSettings', () {
    for (final (name, before, after) in <(String, Object?, Map<String, Object?>)>[
      (
        'changes only the given keys',
        {'confDir': '/c', 'domainSuffix': '.old', 'unknown': 1},
        {'confDir': '/c', 'domainSuffix': '.new', 'unknown': 1},
      ),
      ('replaces a value that is not an object', [1], {'domainSuffix': '.new'}),
      ('works without earlier settings', null, {'domainSuffix': '.new'}),
    ]) {
      test(name, () async {
        write(before);
        await NginxService.saveSettings({'domainSuffix': '.new'});
        expectSaved(after);
      });
    }
  });

  group('NginxTab', () {
    /// Khác hẳn mặc định, trừ `containerName` để thấy được lúc xóa có ghi nó.
    Map<String, Object?> loaded() => {
          'confDir': confDir,
          'domainSuffix': '.old.test',
          'containerName': 'nginx',
          'unknown': 1,
        };

    Finder field(String label) => find.widgetWithText(TextField, label);

    Future<void> idle(WidgetTester tester) async {
      await savesDone();
      await pumpUntil(tester, 'tab dò port xong',
          () => find.byType(CircularProgressIndicator).evaluate().isEmpty);
      expect(tester.takeException(), isNull);
    }

    Future<void> pumpTab(WidgetTester tester) =>
        tester.pumpWidget(const ProviderScope(
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: Locale('en'),
            home: Scaffold(body: NginxTab()),
          ),
        ));

    testWidgets('leaving the tab before the settings are read is harmless',
        (tester) async {
      write(loaded());
      final uncaught = <Object>[];
      await tester.runAsync(() => runZonedGuarded(() async {
            await pumpTab(tester);
            await tester.pumpWidget(const SizedBox());
            await savesDone();
          }, (error, _) => uncaught.add(error))!);

      expect(uncaught, isEmpty);
    });

    Future<void> open(WidgetTester tester, Finder ready) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await pumpTab(tester);
      await pumpUntil(
          tester, 'tab đọc xong', () => ready.evaluate().isNotEmpty);
      await idle(tester);
    }

    Future<void> tap(WidgetTester tester, Finder finder) async {
      await tester.tap(finder);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
    }

    /// Đổi [edits] trong form rồi bấm Save.
    Future<void> edit(WidgetTester tester, Map<String, String> edits) async {
      await tap(tester, find.byIcon(Icons.edit));
      for (final MapEntry(key: label, value: text) in edits.entries) {
        await tester.enterText(field(label), text);
      }
      await tap(tester, find.text(l10n.save));
      await pumpUntil(tester, 'form đóng lại',
          () => find.byIcon(Icons.edit).evaluate().isNotEmpty);
      await idle(tester);
    }

    testWidgets('saves only the edited field, and then shows what was saved',
        (tester) async {
      write(loaded());
      await tester.runAsync(() async {
        await open(tester, find.text('.old.test'));
        // Cửa sổ khác đổi hai giá trị kia.
        write({
          ...loaded(),
          'confDir': '/other/conf.d',
          'containerName': 'other-nginx',
        });

        await edit(tester, {l10n.nginxDomainSuffix: ' .new.test '});
      });

      expectSaved({
        ...loaded(),
        'confDir': '/other/conf.d',
        'containerName': 'other-nginx',
        'domainSuffix': '.new.test',
      });
      expect(find.text('/other/conf.d'), findsOneWidget);
      expect(find.text('other-nginx'), findsOneWidget);
      expect(find.text('.new.test'), findsOneWidget);
    });

    testWidgets('a second save starts from what the first one showed',
        (tester) async {
      write(loaded());
      await tester.runAsync(() async {
        await open(tester, find.text('.old.test'));
        write({...loaded(), 'containerName': 'other-nginx'});
        await edit(tester, {l10n.nginxDomainSuffix: '.new.test'});
        // Trả về đúng giá trị lúc mở tab: vẫn là một thay đổi.
        await edit(tester, {
          l10n.nginxDomainSuffix: '.old.test',
          l10n.nginxContainerName: 'nginx',
        });
      });

      expectSaved(loaded());
    });

    testWidgets('writes the container name the file lacks', (tester) async {
      write({'confDir': confDir, 'domainSuffix': '.old.test'});
      await tester.runAsync(() async {
        await open(tester, find.text('.old.test'));
        await edit(tester, {});
      });

      expectSaved({
        'confDir': confDir,
        'domainSuffix': '.old.test',
        'containerName': 'nginx',
      });
    });

    testWidgets('delete clears every field, whatever another window saved',
        (tester) async {
      write(loaded());
      await tester.runAsync(() async {
        await open(tester, find.text('.old.test'));
        write({
          ...loaded(),
          'confDir': '/other/conf.d',
          'containerName': 'other-nginx',
        });

        await tap(tester, find.byIcon(Icons.delete));
        await tap(tester, find.widgetWithText(FilledButton, l10n.delete));
        await pumpUntil(tester, 'tab trống',
            () => find.text(l10n.nginxInitCreate).evaluate().isNotEmpty);
        await idle(tester);
      });

      expectSaved({
        'confDir': '',
        'domainSuffix': '',
        'containerName': 'nginx',
        'unknown': 1,
      });
      expect(Directory(confDir).existsSync(), isTrue);
    });

    group('without a conf folder', () {
      Map<String, Object?> empty() =>
          {'confDir': '', 'domainSuffix': '', 'containerName': 'nginx'};

      testWidgets('importing a folder keeps the fields another window saved',
          (tester) async {
        FilePicker.platform = FakeFolderPicker(p.dirname(confDir));
        write(empty());
        await tester.runAsync(() async {
          await open(tester, find.text(l10n.nginxImport));
          write({'domainSuffix': '.other.test', 'containerName': 'other-nginx'});

          await tap(tester, find.text(l10n.nginxImport));
          await pumpUntil(tester, 'thư mục đã nhập hiện ra',
              () => find.text('other-nginx').evaluate().isNotEmpty);
          await idle(tester);
        });

        expectSaved({
          'confDir': confDir,
          'domainSuffix': '.other.test',
          'containerName': 'other-nginx',
        });
      });

      testWidgets('a folder made by the app comes with all its settings',
          (tester) async {
        write(empty());
        await tester.runAsync(() async {
          await open(tester, find.text(l10n.nginxInitCreate));
          write({'domainSuffix': '.other.test', 'containerName': 'other-nginx'});

          await tap(tester, find.text(l10n.nginxInitCreate));
          // Gọi thẳng callback: nút Create chạy `mkcert` thật.
          tester
              .widget<NginxInitDialog>(find.byType(NginxInitDialog))
              .onCreated(confDir, 'mine.test');
          await pumpUntil(tester, 'thư mục mới hiện ra',
              () => find.text('.mine.test').evaluate().isNotEmpty);
          await idle(tester);
        });

        expectSaved({
          'confDir': confDir,
          'domainSuffix': '.mine.test',
          'containerName': 'nginx',
        });
      });
    });
  });
}
