// Banner báo config không đọc được: nói đúng file đang giữ dữ liệu, và không phá
// layout của `HomeScreen` ở cửa sổ nhỏ nhất (800x600). Banner báo lần lưu lỗi
// (`SaveErrorBanner`) cũng vậy.
//
// `HomeScreen` đọc config thật, nên mọi `File` được chuyển sang thư mục tạm, xem
// `support/redirect_config_io.dart`. Không bấm "Open folder": nó mở Finder thật.

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/l10n/app_localizations.dart';
import 'package:odoo_auto_config/main.dart';
import 'package:odoo_auto_config/providers/docker_status_provider.dart';
import 'package:odoo_auto_config/providers/locale_provider.dart';
import 'package:odoo_auto_config/providers/odoo_projects_provider.dart';
import 'package:odoo_auto_config/providers/update_provider.dart';
import 'package:odoo_auto_config/services/storage_service.dart';
import 'package:odoo_auto_config/services/update_service.dart';
import 'package:odoo_auto_config/widgets/save_error_banner.dart';
import 'package:odoo_auto_config/widgets/unreadable_config_banner.dart';
import 'package:path/path.dart' as p;

import 'support/redirect_config_io.dart';

class _FakeDockerStatusNotifier extends DockerStatusNotifier {
  _FakeDockerStatusNotifier(this.status);

  final DockerStatus status;

  @override
  DockerStatus build() => status;
}

class _FakeUpdateNotifier extends UpdateNotifier {
  _FakeUpdateNotifier(this.initial);

  final UpdateState initial;

  @override
  UpdateState build() => initial;
}

class _FakeLocaleNotifier extends LocaleNotifier {
  _FakeLocaleNotifier(this.locale);

  final Locale locale;

  @override
  Locale? build() => locale;
}

class _FailingProjectsNotifier extends OdooProjectsNotifier {
  @override
  Future<OdooProjectsState> build() async =>
      throw const FileSystemException('Permission denied');
}

/// Thêm file của `InstanceService`, thứ `HomeScreen` đọc khi mở.
final class _HomeIO extends RedirectConfigIO {
  _HomeIO(super.tempDir);

  @override
  File createFile(String path) => super.createFile(
      p.dirname(path) == p.join(liveConfigDir, 'instances')
          ? p.join(tempDir, p.basename(path))
          : path);
}

void main() {
  // Tên file đích khác tên config, như khi config là symlink.
  const folder = '/Users/nguyen.thi.phuong.thao/.config/odoo_auto_config';
  const originalName = 'workspace-config.json';
  const inPlace = (path: '$folder/$configFileName', movedAside: false);
  const movedAside = (
    path: '$folder/$originalName.corrupt-2026-12-27T09-15-30.123456',
    movedAside: true,
  );

  const saveError = FileSystemException(
    'Cannot open file',
    '$folder/$configFileName.tmp',
    OSError('No space left on device', 28),
  );

  final source = StorageService.unreadableConfig;
  final saveErrorSource = StorageService.lastSaveError;
  final banner = find.byType(MaterialBanner);
  final ownBanner = find.descendant(
      of: find.byType(UnreadableConfigBanner), matching: banner);
  final saveBanner =
      find.descendant(of: find.byType(SaveErrorBanner), matching: banner);

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    // Font mặc định của test rộng gần gấp đôi chữ thật, đo overflow sẽ sai.
    final fonts = p.join(Platform.environment['FLUTTER_ROOT']!, 'bin', 'cache',
        'artifacts', 'material_fonts');
    final roboto = FontLoader('Roboto');
    for (final weight in ['Regular', 'Medium', 'Bold']) {
      final bytes = File(p.join(fonts, 'Roboto-$weight.ttf')).readAsBytesSync();
      roboto.addFont(Future.value(ByteData.sublistView(bytes)));
    }
    await roboto.load();
  });

  void resetReports() {
    StorageService.resetUnreadableConfig();
    saveErrorSource.value = null;
  }

  setUp(resetReports);
  tearDown(resetReports);

  void useMinimumWindow(WidgetTester tester) {
    tester.view.physicalSize = const Size(800, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  group('banner', () {
    Future<void> pumpBanner(WidgetTester tester, Locale locale) async {
      useMinimumWindow(tester);
      await tester.pumpWidget(ProviderScope(
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: locale,
          home: const Scaffold(
            body: Column(
                children: [UnreadableConfigBanner(), SaveErrorBanner()]),
          ),
        ),
      ));
      await tester.pump();
    }

    testWidgets('takes no space when there is no report', (tester) async {
      await pumpBanner(tester, const Locale('en'));

      expect(banner, findsNothing);
      expect(tester.getSize(find.byType(UnreadableConfigBanner)).height, 0);
      expect(tester.getSize(find.byType(SaveErrorBanner)).height, 0);
    });

    for (final locale in AppLocalizations.supportedLocales) {
      final l10n = lookupAppLocalizations(locale);

      testWidgets('says where the data is, until dismissed: $locale',
          (tester) async {
        final inPlaceText = l10n.configUnreadableInPlace(inPlace.path);
        final movedText =
            l10n.configUnreadableMovedAside(movedAside.path, originalName);
        expect(inPlaceText, contains(inPlace.path));
        expect(movedText, contains(movedAside.path));
        expect(movedText.replaceFirst(movedAside.path, ''),
            contains(originalName));

        await pumpBanner(tester, locale);
        source.value = inPlace;
        await tester.pump();
        expect(find.text(inPlaceText), findsOneWidget);
        expect(find.text(movedText), findsNothing);

        source.value = movedAside;
        await tester.pump();
        expect(find.text(movedText), findsOneWidget);
        expect(find.text(inPlaceText), findsNothing);
        expect(tester.takeException(), isNull);

        await tester.tap(find.text(l10n.dismiss));
        await tester.pump();
        expect(banner, findsNothing);
      });

      testWidgets('shows a whole save error, until dismissed: $locale',
          (tester) async {
        final text = l10n.configSaveFailed('$saveError');
        expect(text, contains('$saveError'));

        await pumpBanner(tester, locale);
        saveErrorSource.value = saveError;
        await tester.pump();

        // Nguyên nhân nằm ở cuối câu, nên cắt bớt chữ là mất nó.
        expect(
            tester
                .renderObject<RenderParagraph>(find.text(text))
                .didExceedMaxLines,
            isFalse);
        expect(tester.takeException(), isNull);

        await tester.tap(find.text(l10n.dismiss));
        await tester.pump();
        expect(banner, findsNothing);
      });
    }
  });

  group('HomeScreen at 800x600', () {
    late File config;
    late _HomeIO io;

    setUp(() async {
      final created = await Directory.systemTemp
          .createTemp('oac_home_with_a_rather_long_folder_name_');
      final temp = Directory(await created.resolveSymbolicLinks());
      addTearDown(() => temp.delete(recursive: true));
      config = File(p.join(temp.path, configFileName));
      io = _HomeIO(temp.path)..checkRedirected();
      IOOverrides.global = io;
      addTearDown(() => IOOverrides.global = null);
    });

    Future<void> pumpHome(
      WidgetTester tester,
      Locale locale, {
      DockerStatus docker = const DockerStatus(),
      UpdateState update = const UpdateState(),
      List<Override> overrides = const [],
    }) async {
      useMinimumWindow(tester);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            dockerStatusProvider
                .overrideWith(() => _FakeDockerStatusNotifier(docker)),
            updateProvider.overrideWith(() => _FakeUpdateNotifier(update)),
            localeProvider.overrideWith(() => _FakeLocaleNotifier(locale)),
            ...overrides,
          ],
          child: const OdooAutoConfigApp(),
        ),
      );
      // Màn hình đọc file thật, và lần đọc lại một config hỏng chờ bằng timer.
      final loading = find.byType(CircularProgressIndicator);
      for (var i = 0, idle = 0; idle < 10 && i < 300; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 5)));
        await tester.pump(const Duration(milliseconds: 100));
        idle = loading.evaluate().isEmpty ? idle + 1 : 0;
      }
      expect(loading, findsNothing);
    }

    for (final locale in AppLocalizations.supportedLocales) {
      final l10n = lookupAppLocalizations(locale);

      testWidgets('shows a broken config without overflow: $locale',
          (tester) async {
        config.writeAsStringSync('{"projects": [],}');

        await pumpHome(tester, locale);

        expect(find.text(l10n.configUnreadableInPlace(config.path)),
            findsOneWidget);
        expect(tester.getTopLeft(ownBanner), Offset.zero);
        expect(tester.takeException(), isNull);
      });

      testWidgets('shows a config moved aside without overflow: $locale',
          (tester) async {
        config.writeAsStringSync('{}');
        source.value = movedAside;

        await pumpHome(tester, locale);

        expect(
            find.text(l10n.configUnreadableMovedAside(
                movedAside.path, originalName)),
            findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('names the target after a save over a broken symlinked config',
        (tester) async {
      final target = p.join(p.dirname(config.path), originalName);
      config
        ..writeAsStringSync('{"projects": [],}')
        ..renameSync(target);
      Link(config.path).createSync(target);
      await pumpHome(tester, const Locale('en'));

      // `fseGetType` của `io` nhờ root zone, nên lần lưu không dùng bản global.
      IOOverrides.global = null;
      await tester.runAsync(() => IOOverrides.runWithIOOverrides(
          () => StorageService.addProject({'path': '/p/one'}), io));
      IOOverrides.global = io;
      await tester.pump();

      final copy = source.value!.path;
      expect(copy, startsWith('$target.corrupt-'));
      expect(
          find.text(lookupAppLocalizations(const Locale('en'))
              .configUnreadableMovedAside(copy, originalName)),
          findsOneWidget);
    }, skip: Platform.isWindows); // tạo symlink trên Windows cần quyền riêng

    testWidgets('shows no banner for a valid config', (tester) async {
      config.writeAsStringSync('{}');

      await pumpHome(tester, const Locale('en'));

      expect(banner, findsNothing);
      expect(tester.takeException(), isNull);
    });

    // Regression test cho bug A19: một giá trị sai kiểu che mất cả danh sách.
    testWidgets('opens and shows the projects when values have the wrong type',
        (tester) async {
      config.writeAsStringSync(jsonEncode({
        'settings': {
          'themeMode': 1,
          'seedColor': 'x',
          'locale': 3,
          'shortcuts': [1],
          'gridView': 1,
        },
        'projects': [
          {
            'name': 'old-project',
            'path': p.join(p.dirname(config.path), 'old'),
            'httpPort': '8069',
            'favourite': 'x',
          },
        ],
      }));

      await pumpHome(tester, const Locale('en'));

      expect(find.text('old-project'), findsOneWidget);
      expect(banner, findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('opens and shows why the projects cannot be loaded',
        (tester) async {
      config.writeAsStringSync('{}');

      await pumpHome(tester, const Locale('en'), overrides: [
        odooProjectsProvider.overrideWith(_FailingProjectsNotifier.new),
      ]);

      expect(find.textContaining('Permission denied'), findsOneWidget);
      expect(banner, findsNothing);
      expect(tester.takeException(), isNull);
    });

    const dockerStopped = DockerStatus(installed: true, running: false);
    const updateFound = UpdateState(
      info: UpdateInfo(currentVersion: '2.3.26', latestVersion: '2.3.27'),
    );

    // Regression test cho bug: lần lưu lỗi mà app không nói gì.
    testWidgets('a save that fails while the app is open shows its error',
        (tester) async {
      config.writeAsStringSync('{}');
      await pumpHome(tester, const Locale('en'));
      expect(banner, findsNothing);

      io.wrapTemp = (real) =>
          ObservedFile(real, onWrite: (_, _) async => throw saveError);
      // Như test symlink ở trên: lần lưu dùng `io` qua zone riêng.
      IOOverrides.global = null;
      await tester.runAsync(() => IOOverrides.runWithIOOverrides(
          () => StorageService.addProject({'path': '/p/one'})
              .then<void>((_) {}, onError: (_) {}),
          io));
      IOOverrides.global = io;
      await tester.pump();

      expect(find.textContaining('No space left on device'), findsOneWidget);
    });

    for (final locale in AppLocalizations.supportedLocales) {
      final l10n = lookupAppLocalizations(locale);
      final update = find.text(l10n.updateAvailable('2.3.26', '2.3.27'));
      final docker = find.text(l10n.dockerNotRunningBanner);
      final dismissSaveError =
          find.descendant(of: saveBanner, matching: find.text(l10n.dismiss));

      testWidgets(
          'a long save error hides the update and Docker banners until '
          'dismissed: $locale', (tester) async {
        config.writeAsStringSync('{}');
        // Như khi `sh` in ra nhiều dòng lỗi.
        final stderr = [
          for (var i = 1; i <= 12; i++)
            'sh: line $i: $folder/$configFileName.tmp: Operation not permitted',
        ].join('\n');
        saveErrorSource.value = FileSystemException(
            'Cannot create a private file: $stderr',
            '$folder/$configFileName.tmp');

        await pumpHome(tester, locale,
            docker: dockerStopped, update: updateFound);

        expect(tester.getTopLeft(saveBanner), Offset.zero);
        expect(banner, findsOneWidget);
        expect(update, findsNothing);
        expect(docker, findsNothing);
        expect(tester.takeException(), isNull);

        await tester.tap(dismissSaveError);
        await tester.pump();

        expect(saveBanner, findsNothing);
        expect(update, findsOneWidget);
        expect(docker, findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('an unreadable config hides a save error until dismissed',
        (tester) async {
      config.writeAsStringSync('{"projects": [],}');
      saveErrorSource.value = saveError;

      await pumpHome(tester, const Locale('en'));

      expect(ownBanner, findsOneWidget);
      expect(saveBanner, findsNothing);

      await tester.tap(
          find.descendant(of: ownBanner, matching: find.text('Dismiss')));
      await tester.pump();

      expect(ownBanner, findsNothing);
      expect(saveBanner, findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    // Regression test cho bug: đứng chung với banner Docker hoặc banner cập nhật
    // thì menu bên trái không còn đủ chiều cao, nên banner này hiện một mình.
    for (final locale in AppLocalizations.supportedLocales) {
      final l10n = lookupAppLocalizations(locale);
      final update = find.text(l10n.updateAvailable('2.3.26', '2.3.27'));
      final docker = find.text(l10n.dockerNotRunningBanner);

      for (final moved in [false, true]) {
        testWidgets(
            'hides the update and Docker banners until dismissed: '
            '${moved ? 'moved aside' : 'in place'}, $locale', (tester) async {
          config.writeAsStringSync(moved ? '{}' : '{"projects": [],}');
          if (moved) source.value = movedAside;

          await pumpHome(tester, locale,
              docker: dockerStopped, update: updateFound);

          expect(ownBanner, findsOneWidget);
          expect(update, findsNothing);
          expect(docker, findsNothing);
          expect(tester.takeException(), isNull);

          await tester.tap(find.descendant(
              of: ownBanner, matching: find.text(l10n.dismiss)));
          await tester.pump();

          expect(ownBanner, findsNothing);
          expect(update, findsOneWidget);
          expect(docker, findsOneWidget);
          expect(tester.takeException(), isNull);
        });
      }
    }
  });
}
