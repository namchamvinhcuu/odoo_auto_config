// Cập nhật nhìn từ `HomeScreen`, và trạng thái của `UpdateNotifier`. Regression test cho
// bug D15 và D16: không hỏi được thì app nói "đang dùng bản mới nhất", và mọi lỗi cài đặt
// chỉ có một câu chung.
//
// GitHub là `support/fake_releases.dart`, config nằm trong thư mục tạm. Bản tải về không
// bao giờ thành công ở đây, nên không script nào chạy; trang phát hành và lần cài thành
// công nằm trong `support/update_install_main.dart`.

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/l10n/app_localizations.dart';
import 'package:odoo_auto_config/providers/update_provider.dart';
import 'package:odoo_auto_config/services/app_shutdown.dart';
import 'package:odoo_auto_config/services/update_service.dart';
import 'package:path/path.dart' as p;

import 'support/fake_odoo.dart';
import 'support/fake_releases.dart';
import 'support/folders.dart';
import 'support/home_io.dart';
import 'support/update_home.dart';
import 'support/widget_io.dart';

void main() {
  setUpAll(loadRoboto);

  late FakeReleases releases;
  late String folder;
  late List<int> exits;
  late File quitSignal;

  setUp(() async {
    releases = await FakeReleases.start();
    final temp = tempFolder('update_home_');
    final io = HomeIO(temp)..checkRedirected();
    IOOverrides.global = io;
    addTearDown(() => IOOverrides.global = null);
    // Không có thư mục này thì app không ghi được tín hiệu, và không ai thấy nó thử.
    Directory(io.instancesDir).createSync();
    quitSignal = File(p.join(io.instancesDir, '.quit_all'));

    folder = p.join(temp, 'apps');
    UpdateService.installedAppForTest =
        writeScript(p.join(folder, 'App'), 'exit 0');
    addTearDown(() => UpdateService.installedAppForTest = null);

    exits = [];
    final exitApp = AppShutdown.exitApp;
    AppShutdown.reset();
    AppShutdown.exitApp = exits.add;
    addTearDown(() {
      AppShutdown.exitApp = exitApp;
      AppShutdown.reset();
    });

    // Để cuối, nên nó chạy trước khi thư mục tạm bị xóa. `tearDown` thì chạy sau.
    addTearDown(() {
      expect(exits, isEmpty);
      expect(quitSignal.existsSync(), isFalse);
    });
  });

  group('UpdateNotifier', () {
    late ProviderContainer container;
    late List<String> logged;

    UpdateNotifier notifier() => container.read(updateProvider.notifier);
    UpdateState state() => container.read(updateProvider);

    setUp(() {
      container = ProviderContainer();
      addTearDown(container.dispose);
      logged = [];
      final print = debugPrint;
      debugPrint = (message, {wrapWidth}) => logged.add('$message');
      addTearDown(() => debugPrint = print);
    });

    Future<void> updateFound() async {
      state();
      await waitFor('lần kiểm tra lúc mở', () => state().hasUpdate);
    }

    // Lỗi không ai bắt thì `flutter test` tự báo đỏ.
    test('a failed check at the start is only logged', () async {
      await releases.stop();
      state();
      await waitFor('lần kiểm tra lúc mở', () => logged.isNotEmpty);

      expect(logged.single, contains('cannot check'));
      expect(state().info, isNull);
      await expectLater(notifier().checkForUpdate(), throwsA(anything));
    });

    test('no newer version: nothing to show', () async {
      releases.version = UpdateService.getCurrentVersion();
      expect(await notifier().checkForUpdate(), isFalse);
      expect(state().info, isNull);
    });

    test('an update runs once, and a check does not reset it', () async {
      final hold = releases.hold = Completer<void>();
      await updateFound();
      final first = expectLater(notifier().performUpdate(),
          throwsA(isA<UpdateDownloadException>()));
      await waitFor('lần tải', () => releases.downloads == 1);
      expect(state().updating, isTrue);

      releases.version = '99.0.1';
      expect(await notifier().checkForUpdate(), isTrue);
      expect(state().updating, isTrue);
      expect(state().info!.latestVersion, '99.0.0');

      await notifier().performUpdate();
      expect(releases.downloads, 1);

      hold.complete();
      await first;
    });

    test('after a failure the user can try again', () async {
      await updateFound();
      for (var attempt = 1; attempt <= 2; attempt++) {
        await expectLater(notifier().performUpdate(),
            throwsA(isA<UpdateDownloadException>()));
        expect(state().updating, isFalse);
        expect(state().hasUpdate, isTrue);
        expect(releases.downloads, attempt);
      }
    });

    test('without an update there is nothing to perform', () async {
      releases.version = '0.0.1';
      state();
      await notifier().performUpdate();
      expect(releases.downloads, 0);
      expect(state().updating, isFalse);
      await waitFor('lần kiểm tra lúc mở', () => releases.checks == 1);
    });
  });

  group('Check Update', () {
    final upToDate =
        l10n.updateUpToDate(UpdateService.getCurrentVersion());

    /// Mở app khi chưa có bản mới, rồi bấm nút sau [change].
    Future<void> check(WidgetTester tester, void Function() change) async {
      releases.version = UpdateService.getCurrentVersion();
      await openHome(tester);
      await settle(tester, 'lần kiểm tra lúc mở', () => releases.checks == 1);
      await settleABit(tester);
      // Không ai hỏi, nên app không nói gì.
      expect(find.byType(SnackBar), findsNothing);
      change();
      await tester.tap(find.text('Check Update'));
    }

    testWidgets('says that this version is up to date', (tester) async {
      await check(tester, () {});
      await settle(tester, 'câu trả lời', () => shows(upToDate));

      expect(shows(l10n.updateCheckFailed), isFalse);
    });

    testWidgets('says that it could not check', (tester) async {
      await check(tester, () => releases.status = HttpStatus.forbidden);
      await settle(tester, 'câu trả lời', () => shows(l10n.updateCheckFailed));

      expect(shows(upToDate), isFalse);
      expect(find.byType(MaterialBanner), findsNothing);
      expect(find.byType(SnackBarAction), findsNothing);
    });

    testWidgets('shows a version that came out meanwhile', (tester) async {
      await check(tester, () => releases.version = '99.0.0');
      await settle(tester, 'banner', () => shows('99.0.0'));

      expect(find.byType(MaterialBanner), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
    });
  });

  testWidgets('a failed check at the start shows nothing', (tester) async {
    releases.status = HttpStatus.forbidden;
    await openHome(tester);
    await settle(tester, 'lần kiểm tra lúc mở', () => releases.checks == 1);
    await settleABit(tester);

    expect(find.byType(SnackBar), findsNothing);
    expect(find.byType(MaterialBanner), findsNothing);
  });

  group('Update now', () {
    final dialog = find.byType(AlertDialog);

    /// Mở app và hộp thoại hỏi lại.
    Future<void> ask(WidgetTester tester,
        {Locale locale = const Locale('en'),
        Size size = const Size(1600, 1000)}) async {
      final text = lookupAppLocalizations(locale);
      await openHome(tester, locale: locale, size: size);
      await settle(tester, 'banner', () => shows(text.updateNow));
      await tester.tap(find.text(text.updateNow));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
    }

    Future<void> confirm(WidgetTester tester) async {
      await tester.tap(find.descendant(
          of: dialog, matching: find.widgetWithText(FilledButton, 'Update now')));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(dialog, findsNothing);
    }

    for (final locale in AppLocalizations.supportedLocales) {
      testWidgets('asks first, and closing the question does nothing: $locale',
          (tester) async {
        await ask(tester, locale: locale, size: const Size(800, 600));
        final question =
            lookupAppLocalizations(locale).updateConfirm('99.0.0');
        expect(question, contains('99.0.0'));
        expect(find.descendant(of: dialog, matching: find.text(question)),
            findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.tap(
            find.descendant(of: dialog, matching: find.byIcon(Icons.close)));
        await settleABit(tester);

        expect(dialog, findsNothing);
        expect(releases.downloads, 0);
        expect(find.byType(SnackBar), findsNothing);
        expect(find.byType(MaterialBanner), findsOneWidget);
      });
    }

    testWidgets('while it runs, the banner cannot be dismissed',
        (tester) async {
      final hold = releases.hold = Completer<void>();
      await ask(tester);
      expect(enabled(tester, l10n.dismiss), isTrue);
      await confirm(tester);
      await settle(tester, 'lần tải', () => releases.downloads == 1);

      expect(enabled(tester, l10n.dismiss), isFalse);
      expect(enabled(tester, 'Check Update'), isFalse);
      expect(find.text(l10n.updateNow), findsNothing);

      hold.complete();
      await settle(tester, 'lỗi', () => shows(l10n.updateDownloadFailed));
      expect(enabled(tester, l10n.dismiss), isTrue);
      expect(find.text(l10n.updateNow), findsOneWidget);

      await tester.tap(find.text(l10n.dismiss));
      await tester.pump();
      expect(find.byType(MaterialBanner), findsNothing);
    });

    testWidgets('says why the download failed', (tester) async {
      await ask(tester);
      await confirm(tester);
      await settle(tester, 'lỗi', () => find.byType(SnackBar).evaluate().isNotEmpty);

      expect(find.textContaining(RegExp('^${RegExp.escape(l10n.updateDownloadFailed)}\n.*404')),
          findsOneWidget);
    });

    // Regression test: Flutter giữ một SnackBar có nút mãi mãi, và mọi câu sau phải chờ
    // nó.
    testWidgets('the message goes away by itself after a failed update',
        (tester) async {
      await ask(tester);
      await confirm(tester);
      await settle(tester, 'lỗi', () => find.byType(SnackBar).evaluate().isNotEmpty);

      // Còn đủ lâu để đọc và bấm nút.
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 7));
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(SnackBarAction), findsOneWidget);

      await tester.pump(const Duration(seconds: 7));
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('says why the installation failed', (tester) async {
      lockFolder(folder);
      await ask(tester);
      await confirm(tester);
      await settle(tester, 'lỗi', () => find.byType(SnackBar).evaluate().isNotEmpty);

      expect(
          find.textContaining(RegExp(
              '^${RegExp.escape(l10n.updateInstallFailed)}\n.*Permission denied')),
          findsOneWidget);
      expect(releases.downloads, 0);
      expect(find.text(l10n.updateNow), findsOneWidget);
    });
  });
}
