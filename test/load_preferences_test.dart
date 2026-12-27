// Regression test cho bug: một giá trị sai kiểu trong config (vd "httpPort":
// "8069") làm `main` ném lỗi trước `runApp`, nên cửa sổ không mở. Config đó vẫn
// đọc được, nên không được coi là hỏng và không được chuyển đi.
//
// Chạy trên file thật trong thư mục tạm, xem `support/redirect_config_io.dart`.

@Timeout(Duration(seconds: 20))
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/main.dart';
import 'package:odoo_auto_config/models/project_info.dart';
import 'package:odoo_auto_config/providers/locale_provider.dart';
import 'package:odoo_auto_config/providers/odoo_projects_provider.dart';
import 'package:odoo_auto_config/providers/profile_provider.dart';
import 'package:odoo_auto_config/providers/shortcut_provider.dart';
import 'package:odoo_auto_config/providers/theme_provider.dart';
import 'package:odoo_auto_config/services/shortcut_service.dart';
import 'package:odoo_auto_config/services/storage_service.dart';
import 'package:path/path.dart' as p;

import 'support/redirect_config_io.dart';

class _Log extends Fake implements Stdout {
  final lines = <String>[];

  @override
  void writeln([Object? object = '']) => lines.add('$object');
}

final class _LoggingIO extends RedirectConfigIO {
  _LoggingIO(super.tempDir);

  final log = _Log();

  @override
  Stdout get stderr => log;
}

void main() {
  final shortcut = ShortcutSpec(
      ctrl: true, alt: true, triggerKeyId: LogicalKeyboardKey.keyT.keyId);

  // Mọi giá trị đều khác mặc định, để thấy được cái nào đã đọc.
  Map<String, dynamic> validSettings() => {
        'themeMode': 'dark',
        'seedColor': 0xFF009688,
        'windowSize': 'small',
        'locale': 'vi',
        'shortcuts': {ShortcutActions.newWindow: shortcut.toJson()},
        'gridView': false,
      };
  Map<String, dynamic> project(String name, Object httpPort) =>
      {'name': name, 'path': '/p/$name', 'httpPort': httpPort};

  late Directory temp;
  late File config;
  late _LoggingIO io;
  late ProviderContainer container;

  Future<T> isolated<T>(Future<T> Function() body) =>
      IOOverrides.runWithIOOverrides(body, io);

  Future<void> write(Map<String, dynamic> settings,
          List<Map<String, dynamic>> projects) =>
      config.writeAsString(
          jsonEncode({'settings': settings, 'projects': projects}));

  Iterable<String> failures() =>
      io.log.lines.where((line) => line.startsWith('Cannot load '));

  List<String>? projectNames() => container
      .read(odooProjectsProvider)
      .valueOrNull
      ?.projects
      .map((project) => project.name)
      .toList();

  setUp(() async {
    final created = await Directory.systemTemp.createTemp('oac_preferences_');
    temp = Directory(await created.resolveSymbolicLinks());
    addTearDown(() => temp.delete(recursive: true));
    config = File(p.join(temp.path, configFileName));
    io = _LoggingIO(temp.path)..checkRedirected();
    StorageService.resetUnreadableConfig();
    addTearDown(StorageService.resetUnreadableConfig);
    container = ProviderContainer();
    addTearDown(container.dispose);
  });

  group('loadPreferences', () {
    /// [failing] = tên của các phần không đọc được, như trong log.
    Future<void> loadAndCheck(Set<String> failing) async {
      final bytes = await config.readAsBytes();
      final reports = <UnreadableConfig?>[];
      void record() => reports.add(StorageService.unreadableConfig.value);
      StorageService.unreadableConfig.addListener(record);
      addTearDown(
          () => StorageService.unreadableConfig.removeListener(record));

      await isolated(() => loadPreferences(container));

      final theme = container.read(themeProvider);
      final themeFails = failing.contains('theme');
      expect((
        theme.themeMode,
        theme.seedColor,
        theme.windowSize
      ), themeFails
          ? (ThemeMode.system, const ThemeState().seedColor, WindowSize.large)
          : (ThemeMode.dark, const Color(0xFF009688), WindowSize.small));
      expect(container.read(localeProvider),
          failing.contains('locale') ? isNull : const Locale('vi'));
      expect(
          container.read(shortcutProvider).shortcuts,
          failing.contains('shortcuts')
              ? ShortcutService.defaults()
              : {ShortcutActions.newWindow: shortcut});
      final projects = container.read(odooProjectsProvider);
      if (failing.contains('Odoo projects')) {
        expect(projects.hasError, isTrue);
        expect(projects.isLoading, isFalse);
      } else {
        expect(projects.requireValue.gridView, isFalse);
        expect(projectNames(), ['demo']);
      }

      // Có lỗi nào thì log lỗi đó, kèm lý do.
      expect(failures(), hasLength(failing.length));
      for (final name in failing) {
        expect(
            failures(),
            contains(allOf(startsWith('Cannot load $name from the config: '),
                contains('is not a subtype of type'))));
      }

      expect(reports, isEmpty);
      expect(await config.readAsBytes(), bytes);
      expect(temp.listSync().map((entity) => p.basename(entity.path)),
          [configFileName]);
    }

    test('loads every preference of a valid config', () async {
      await write(validSettings(), [project('demo', 8069)]);
      await loadAndCheck({});
    });

    for (final (key, badValue, failing) in <(String, Object, String)>[
      ('themeMode', 1, 'theme'),
      ('seedColor', 'teal', 'theme'),
      ('locale', 3, 'locale'),
      ('shortcuts', [1], 'shortcuts'),
      ('gridView', 'no', 'Odoo projects'),
    ]) {
      test('loads the others when $key has the wrong type', () async {
        await write(
            validSettings()..[key] = badValue, [project('demo', 8069)]);
        await loadAndCheck({failing});
      });
    }

    test('loads the others when a project has its port as text', () async {
      await write(validSettings(),
          [project('demo', 8069), project('bad', '8069')]);
      await loadAndCheck({'Odoo projects'});
    });

    test('completes when nothing can be loaded', () async {
      await write({
        'themeMode': 1,
        'seedColor': 'teal',
        'locale': 3,
        'shortcuts': [1],
        'gridView': 'no',
      }, [
        project('bad', '8069')
      ]);
      await loadAndCheck({'theme', 'locale', 'shortcuts', 'Odoo projects'});
    });

    for (final (name, settings, badPort) in <(String, Object, Object)>[
      ('port', false, '8069'),
      ('gridView', 'no', 8069),
    ]) {
      test('the projects appear on reload once a bad $name is fixed',
          () async {
        await write(
            validSettings()..['gridView'] = settings, [project('demo', badPort)]);
        await isolated(() => loadPreferences(container));
        expect(container.read(odooProjectsProvider).hasError, isTrue);

        await write(validSettings(), [project('demo', 8069)]);
        await isolated(container.read(odooProjectsProvider.notifier).reload);

        expect(container.read(odooProjectsProvider).hasError, isFalse);
        expect(projectNames(), ['demo']);
      });
    }

    test('adding a project keeps a bad entry in the config', () async {
      final bad = project('bad', '8069');
      await write(validSettings(), [bad]);
      await isolated(() => loadPreferences(container));

      const added = ProjectInfo(
        name: 'new',
        path: '/p/new',
        description: '',
        httpPort: 8070,
        longpollingPort: 8073,
        createdAt: '2026-01-01',
      );
      // Lưu xong mới đọc lại, và lần đọc lại gặp giá trị sai.
      await expectLater(
          isolated(() =>
              container.read(odooProjectsProvider.notifier).addProject(added)),
          throwsA(isA<TypeError>()));

      expect(jsonDecode(await config.readAsString()), {
        'settings': validSettings(),
        'projects': [bad, added.toJson()],
      });
      expect(StorageService.unreadableConfig.value, isNull);
      expect(temp.listSync().where((e) => e.path.contains('.corrupt-')),
          isEmpty);
    });
  });

  // Regression test cho bug: một giá trị sai làm cả giao diện về mặc định, rồi đổi
  // chế độ sáng/tối ghi luôn màu mặc định đè lên màu đã lưu, và ngược lại.
  for (final (badKey, badValue, change, savedValue)
      in <(String, Object, Future<void> Function(ThemeNotifier), Object)>[
    ('themeMode', 1, (theme) => theme.setThemeMode(ThemeMode.light), 'light'),
    (
      'seedColor',
      'teal',
      (theme) => theme.setSeedColor(const Color(0xFFF44336)),
      0xFFF44336
    ),
  ]) {
    test('replacing a bad $badKey changes nothing else', () async {
      await write(validSettings()..[badKey] = badValue, []);
      await isolated(() => loadPreferences(container));

      await isolated(() => change(container.read(themeProvider.notifier)));

      expect(jsonDecode(await config.readAsString()), {
        'settings': validSettings()..[badKey] = savedValue,
        'projects': <Object>[],
      });
    });
  }

  // Regression test cho bug: lần đọc lại lỗi thì trạng thái loading còn mãi, và
  // màn hình Profiles quay vòng không dứt.
  test('refreshing profiles with a bad value ends in an error, then recovers',
      () async {
    Future<void> writeProfile(Object dbPort) => config.writeAsString(jsonEncode({
          'profiles': [
            {'id': '1', 'name': 'demo', 'dbPort': dbPort},
          ],
        }));
    String shown() => container.read(profileProvider).when(
          loading: () => 'loading',
          error: (_, _) => 'error',
          data: (state) => state.profiles.single.name,
        );
    Future<void> refresh() =>
        isolated(container.read(profileProvider.notifier).refresh);

    await writeProfile(5432);
    await isolated(() => container.read(profileProvider.future));
    expect(shown(), 'demo');

    await writeProfile('5432');
    await refresh();
    expect(shown(), 'error');

    await writeProfile(5432);
    await refresh();
    expect(shown(), 'demo');
  });
}
