// Regression test cho bug: "gitAccounts" sai kiểu trong config được coi như danh
// sách rỗng, nên lần thêm tài khoản kế tiếp ghi đè lên và mất mọi token cũ.
//
// Chạy trên file thật trong thư mục tạm, xem `support/redirect_config_io.dart`.

@Timeout(Duration(seconds: 20))
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/l10n/app_localizations.dart';
import 'package:odoo_auto_config/providers/settings_provider.dart';
import 'package:odoo_auto_config/screens/settings/git_tab.dart';
import 'package:odoo_auto_config/services/storage_service.dart';
import 'package:path/path.dart' as p;

import 'support/redirect_config_io.dart';

/// Không dò Python, Docker và PostgreSQL thật.
class _GitOnlySettings extends SettingsNotifier {
  @override
  Future<void> scanEnvironment() async {}
}

class _CountedReads extends ObservedFile {
  _CountedReads(super.real, this.onRead);

  final void Function() onRead;

  @override
  Future<Uint8List> readAsBytes() {
    onRead();
    return super.readAsBytes();
  }
}

class _Abort implements Exception {}

void main() {
  Map<String, dynamic> account(String name) => {
        'name': name,
        'username': '$name-user',
        'email': '$name@example.com',
        'token': 'token-$name',
      };
  final saved = [account('first'), account('second')];
  final malformed = <String, Object>{
    'an object': {'first': account('first')},
    'a list with one entry that is not an object': [account('first'), 'second'],
  };

  late Directory temp;
  late File config;
  late RedirectConfigIO io;

  String content(Object? accounts) => jsonEncode({
        'settings': {
          'locale': 'vi',
          'gitAccounts': accounts,
          'defaultGitAccount': 'second',
        },
      });

  setUp(() async {
    final created = await Directory.systemTemp.createTemp('oac_git_accounts_');
    temp = Directory(await created.resolveSymbolicLinks());
    addTearDown(() => temp.delete(recursive: true));
    config = File(p.join(temp.path, configFileName));
    io = RedirectConfigIO(temp.path)..checkRedirected();
    StorageService.resetUnreadableConfig();
    addTearDown(StorageService.resetUnreadableConfig);
  });

  // Regression test cho bug: ép kiểu ném lỗi, nên tạo PR và publish bị hỏng.
  group('the default token', () {
    for (final (name, accounts, defaultName, expected)
        in <(String, Object, String?, String?)>[
      ('an object', {'first': account('first')}, null, null),
      ('a string', 'first', null, null),
      ('a list without any account', ['first', 1], null, null),
      (
        'a mixed list, no default set',
        ['x', account('first'), account('second')],
        null,
        'token-first',
      ),
      (
        'a mixed list, with a default',
        [account('first'), null, account('second')],
        'second',
        'token-second',
      ),
    ]) {
      test('with gitAccounts as $name', () async {
        await config.writeAsString(jsonEncode({
          'settings': {
            'gitAccounts': accounts,
            'defaultGitAccount': defaultName,
          },
        }));

        expect(
            await IOOverrides.runWithIOOverrides(
                StorageService.getDefaultGitToken, io),
            expected);
      });
    }
  });

  group('provider', () {
    late ProviderContainer container;

    SettingsState state() => container.read(settingsProvider);
    SettingsNotifier notifier() => container.read(settingsProvider.notifier);

    Future<T> isolated<T>(Future<T> Function() body) =>
        IOOverrides.runWithIOOverrides(body, io);

    Future<void> reload() => isolated(notifier().reloadGitAccounts);

    /// Các hàm sửa tài khoản không trả về Future. Lần lưu này xếp hàng sau lần
    /// lưu của [action] rồi tự hủy, nên không ghi gì.
    Future<void> runAndSettle(void Function() action) => isolated(() async {
          action();
          await expectLater(
              StorageService.updateSettings((_) => throw _Abort()),
              throwsA(isA<_Abort>()));
        });

    setUp(() {
      container = ProviderContainer(
          overrides: [settingsProvider.overrideWith(_GitOnlySettings.new)]);
      addTearDown(container.dispose);
    });

    malformed.forEach((name, bad) {
      group('gitAccounts as $name', () {
        test('is flagged and not changed; works again once fixed', () async {
          await config.writeAsString(content(bad));
          await reload();
          expect(state().gitUnreadable, isTrue);
          expect(state().gitLoaded, isTrue);
          expect(state().gitAccounts, isEmpty);

          await runAndSettle(() {
            notifier().addGitAccount(account('new'));
            expect(state().gitAccounts, isEmpty);
            notifier().editGitAccount(0, account('new'));
            expect(state().gitAccounts, isEmpty);
          });
          expect(await config.readAsString(), content(bad));

          await config.writeAsString(content(saved));
          await reload();
          expect(state().gitUnreadable, isFalse);
          expect(state().gitAccounts, saved);
          expect(state().defaultGitAccount, 'second');

          await runAndSettle(() => notifier().addGitAccount(account('new')));
          expect(jsonDecode(await config.readAsString()),
              jsonDecode(content([...saved, account('new')])));
          expect(state().gitUnreadable, isFalse);
        });

        for (final (action, run) in <(String, void Function())>[
          ('add', () => notifier().addGitAccount(account('new'))),
          ('edit', () => notifier().editGitAccount(0, account('new'))),
          ('delete', () => notifier().deleteGitAccount(0)),
          ('set default', () => notifier().setDefaultGitAccount('first')),
        ]) {
          test('written after the load is not overwritten by: $action',
              () async {
            await config.writeAsString(content(saved));
            await reload();
            expect(state().gitAccounts, saved);

            await config.writeAsString(content(bad));
            await runAndSettle(run);
            // Trạng thái được đọc lại sau khi lần lưu bị từ chối.
            for (var i = 0; i < 200 && !state().gitUnreadable; i++) {
              await Future<void>.delayed(const Duration(milliseconds: 5));
            }

            expect(state().gitUnreadable, isTrue);
            expect(state().gitAccounts, isEmpty);
            expect(state().defaultGitAccount, isNull);
            expect(await config.readAsString(), content(bad));
            expect(StorageService.unreadableConfig.value, isNull);
          });
        }
      });
    });

    test('a config without accounts is not flagged, and one can be added',
        () async {
      await config.writeAsString('{}');
      await reload();
      expect(state().gitUnreadable, isFalse);

      await runAndSettle(() => notifier().addGitAccount(account('new')));

      expect(jsonDecode(await config.readAsString()), {
        'settings': {
          'gitAccounts': [account('new')],
          'defaultGitAccount': 'new',
        },
      });
    });
  });

  group('GitTab', () {
    final l10n = lookupAppLocalizations(const Locale('en'));
    final error = find.text(l10n.gitAccountsUnreadable);
    late int reads;

    setUp(() {
      reads = 0;
      io.wrapConfig = (real) => _CountedReads(real, () => reads++);
      IOOverrides.global = io;
      addTearDown(() => IOOverrides.global = null);
    });

    bool canAdd(WidgetTester tester) => tester
        .widget<ButtonStyleButton>(find.ancestor(
            of: find.text('Add Account'),
            matching: find.bySubtype<ButtonStyleButton>()))
        .enabled;

    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 20; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 5)));
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    Future<void> pumpTab(WidgetTester tester) async {
      await tester.pumpWidget(ProviderScope(
        overrides: [settingsProvider.overrideWith(_GitOnlySettings.new)],
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: Locale('en'),
          home: Scaffold(body: GitTab()),
        ),
      ));
      await tester.pump();
      expect(canAdd(tester), isFalse, reason: 'not loaded yet');
      await settle(tester);

      // Tab gọi đọc trong `build`: đọc xong mà còn đọc hay vẽ tiếp là lặp mãi.
      final readsWhenLoaded = reads;
      expect(readsWhenLoaded, greaterThan(0));
      await settle(tester);
      expect(reads, readsWhenLoaded);
      expect(tester.binding.hasScheduledFrame, isFalse);
      expect(tester.takeException(), isNull);
    }

    malformed.forEach((name, bad) {
      testWidgets('shows the error and disables Add for $name', (tester) async {
        config.writeAsStringSync(content(bad));

        await pumpTab(tester);

        expect(error, findsOneWidget);
        expect(canAdd(tester), isFalse);
        expect(find.byType(ListTile), findsNothing);
        expect(find.text('No Git accounts configured'), findsNothing);
      });
    });

    testWidgets('lists the accounts and enables Add', (tester) async {
      config.writeAsStringSync(content(saved));

      await pumpTab(tester);

      expect(error, findsNothing);
      expect(canAdd(tester), isTrue);
      expect(find.text('first'), findsOneWidget);
      expect(find.text('second'), findsOneWidget);
    });

    testWidgets('enables Add when there are no accounts', (tester) async {
      config.writeAsStringSync('{}');

      await pumpTab(tester);

      expect(error, findsNothing);
      expect(canAdd(tester), isTrue);
      expect(find.text('No Git accounts configured'), findsOneWidget);
    });
  });
}
