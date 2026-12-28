// Tab Git và dialog tài khoản: tên trùng bị chặn trước khi lưu, thay đổi bị từ chối
// thì người dùng được báo lý do, và tên không phải chuỗi vẫn hiện được.
//
// Chạy trên file thật trong thư mục tạm, xem `support/redirect_config_io.dart`.

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/l10n/app_localizations.dart';
import 'package:odoo_auto_config/providers/settings_provider.dart';
import 'package:odoo_auto_config/screens/settings/git_account_dialog.dart';
import 'package:odoo_auto_config/screens/settings/git_tab.dart';
import 'package:path/path.dart' as p;

import 'support/redirect_config_io.dart';
import 'support/widget_io.dart';

/// Không dò Python, Docker và PostgreSQL thật.
class _GitOnlySettings extends SettingsNotifier {
  @override
  Future<void> scanEnvironment() async {}
}

void main() {
  final l10n = lookupAppLocalizations(const Locale('en'));
  Map<String, dynamic> account(String name) => {
        'name': name,
        'username': '$name-user',
        'email': '$name@example.com',
        'token': 'token-$name',
      };
  final first = account('first');
  final second = account('second');

  late File config;

  setUp(() async {
    final created = await Directory.systemTemp.createTemp('oac_git_tab_');
    final temp = Directory(await created.resolveSymbolicLinks());
    addTearDown(() => temp.delete(recursive: true));
    config = File(p.join(temp.path, configFileName));
    IOOverrides.global = RedirectConfigIO(temp.path)..checkRedirected();
    addTearDown(() => IOOverrides.global = null);
  });

  String content(Object accounts, {String defaultName = 'first'}) =>
      jsonEncode({
        'settings': {
          'gitAccounts': accounts,
          'defaultGitAccount': defaultName,
        },
      });

  Future<void> openTab(WidgetTester tester, Object accounts) async {
    config.writeAsStringSync(content(accounts));
    await tester.pumpWidget(ProviderScope(
      overrides: [settingsProvider.overrideWith(_GitOnlySettings.new)],
      child: const MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: Locale('en'),
        home: Scaffold(body: GitTab()),
      ),
    ));
    await pumpUntil(tester, 'danh sách tài khoản',
        () => find.byType(ListTile).evaluate().isNotEmpty);
  }

  Finder button(String name, IconData icon) => find.descendant(
      of: find.widgetWithText(ListTile, name), matching: find.byIcon(icon));
  final save = find.widgetWithText(FilledButton, l10n.save);
  final dialog = find.byType(GitAccountDialog);

  Future<void> openDialog(WidgetTester tester, Finder opener) async {
    await tester.tap(opener);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(dialog, findsOneWidget);
  }

  Future<void> enter(WidgetTester tester, String label, String text) async {
    await tester.enterText(find.widgetWithText(TextField, label), text);
    await tester.pump();
  }

  /// Bấm, rồi chờ lần lưu, lần đọc lại sau nó và thông báo nếu có.
  Future<void> tapAndSettle(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.pump();
    await savesDone();
    for (var i = 0; i < 10; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(tester.takeException(), isNull);
  }

  void expectSnackBar(String text) => expect(
      find.descendant(of: find.byType(SnackBar), matching: find.text(text)),
      findsOneWidget);

  testWidgets('an account whose name is not text is shown and can be default',
      (tester) async {
    final odd = {...second, 'name': 123};
    await tester.runAsync(() async {
      await openTab(tester, [first, odd]);
      expect(tester.takeException(), isNull);
      expect(find.text('123'), findsOneWidget);

      await tapAndSettle(tester, button('123', Icons.star_border));
    });

    expect(jsonDecode(config.readAsStringSync()),
        jsonDecode(content([first, odd], defaultName: '123')));
    expect(button('123', Icons.star_border), findsNothing);
    expect(find.byType(SnackBar), findsNothing);
  });

  group('a taken name cannot be saved', () {
    void expectSave(WidgetTester tester, {required bool enabled}) {
      expect(tester.widget<FilledButton>(save).enabled, enabled);
      expect(find.text(l10n.gitAccountNameTaken),
          enabled ? findsNothing : findsOneWidget);
    }

    testWidgets('for a new account', (tester) async {
      await tester.runAsync(() async {
        await openTab(tester, [first, second]);
        await openDialog(tester, find.text('Add Account'));
        await enter(tester, 'Token *', 'token');

        await enter(tester, 'Display Name *', ' second ');
        expectSave(tester, enabled: false);

        await enter(tester, 'Display Name *', 'third');
        expectSave(tester, enabled: true);
      });
    });

    testWidgets('for another account, but its own name can', (tester) async {
      await tester.runAsync(() async {
        await openTab(tester, [first, second]);
        await openDialog(tester, button('second', Icons.edit));
        expectSave(tester, enabled: true);

        await enter(tester, 'Display Name *', 'first');
        expectSave(tester, enabled: false);
      });
    });
  });

  testWidgets('an edit keeps a token that another window changed',
      (tester) async {
    final newToken = {...second, 'token': 'new-token'};
    await tester.runAsync(() async {
      await openTab(tester, [first, second]);
      await openDialog(tester, button('second', Icons.edit));
      config.writeAsStringSync(content([first, newToken]));

      await enter(tester, 'Email', 'new@example.com');
      await tapAndSettle(tester, save);
    });

    expect(
        jsonDecode(config.readAsStringSync()),
        jsonDecode(content([
          first,
          {...newToken, 'email': 'new@example.com'},
        ])));
    expect(find.textContaining('new@example.com'), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
  });

  group('a refused change says why:', () {
    for (final (name, icon) in [
      ('delete', Icons.delete),
      ('set default', Icons.star_border),
      ('edit', Icons.edit),
    ]) {
      testWidgets('$name of an account that is gone', (tester) async {
        await tester.runAsync(() async {
          await openTab(tester, [first, second]);
          var change = button('second', icon);
          if (icon == Icons.edit) {
            await openDialog(tester, change);
            await enter(tester, 'Token *', 'new-token');
            change = save;
          }
          config.writeAsStringSync(content([first]));

          await tapAndSettle(tester, change);
        });

        expectSnackBar(l10n.gitAccountMissing);
        expect(find.byType(ListTile), findsOneWidget);
        expect(config.readAsStringSync(), content([first]));
      });
    }

    testWidgets('add with a name another window just took', (tester) async {
      await tester.runAsync(() async {
        await openTab(tester, [first]);
        await openDialog(tester, find.text('Add Account'));
        await enter(tester, 'Display Name *', 'second');
        await enter(tester, 'Token *', 'other-token');
        config.writeAsStringSync(content([first, second]));

        await tapAndSettle(tester, save);
      });

      expectSnackBar(l10n.gitAccountNameTaken);
      expect(find.byType(ListTile), findsNWidgets(2));
      expect(config.readAsStringSync(), content([first, second]));
    });

    testWidgets('delete when the accounts became unreadable', (tester) async {
      await tester.runAsync(() async {
        await openTab(tester, [first, second]);
        config.writeAsStringSync(content({'first': first}));

        await tapAndSettle(tester, button('second', Icons.delete));
      });

      expectSnackBar(l10n.gitAccountsUnreadable);
      expect(config.readAsStringSync(), content({'first': first}));
    });
  });
}
