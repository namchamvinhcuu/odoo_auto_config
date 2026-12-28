// Regression test cho bug: một giá trị sai kiểu trong config (vd "httpPort":
// "8069") làm `main` ném lỗi trước `runApp`, nên cửa sổ không mở. Config đó vẫn
// đọc được, nên không được coi là hỏng và không được chuyển đi.
//
// Danh sách project và profile chấp nhận mọi giá trị sai kiểu bên trong, nên chỉ
// còn lỗi đọc file mới làm chúng tải thất bại.
//
// Chạy trên file thật trong thư mục tạm, xem `support/redirect_config_io.dart`.

@Timeout(Duration(seconds: 20))
library;

import 'dart:async';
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
  _LoggingIO(super.tempDir, {super.root});

  final log = _Log();

  @override
  Stdout get stderr => log;
}

/// Đọc luôn thất bại, như khi không có quyền.
class _DeniedFile extends ObservedFile {
  _DeniedFile(super.real);

  @override
  Future<Uint8List> readAsBytes() async =>
      throw const FileSystemException('Permission denied');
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
    Future<void> loadAndCheck(Set<String> failing,
        {String reason = 'is not a subtype of type',
        bool gridView = false,
        List<String> projects = const ['demo']}) async {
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
      final loaded = container.read(odooProjectsProvider);
      if (failing.contains('Odoo projects')) {
        expect(loaded.hasError, isTrue);
        expect(loaded.isLoading, isFalse);
      } else {
        expect(loaded.requireValue.gridView, gridView);
        expect(projectNames(), projects);
      }

      // Có lỗi nào thì log lỗi đó, kèm lý do.
      expect(failures(), hasLength(failing.length));
      for (final name in failing) {
        expect(
            failures(),
            contains(allOf(startsWith('Cannot load the $name: '),
                contains(reason))));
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
    ]) {
      test('loads the others when $key has the wrong type', () async {
        await write(
            validSettings()..[key] = badValue, [project('demo', 8069)]);
        await loadAndCheck({failing});
      });
    }

    // Regression test cho bug A19: một giá trị sai che mất cả danh sách project.
    test('loads everything when a project has its port as text', () async {
      await write(validSettings(),
          [project('demo', 8069), project('bad', '8169')]);
      await loadAndCheck({}, projects: ['bad', 'demo']);
      expect(
          container
              .read(odooProjectsProvider)
              .requireValue
              .projects
              .map((project) => project.httpPort),
          [8169, 8069]);
    });

    test('uses the default view when gridView has the wrong type', () async {
      await write(
          validSettings()..['gridView'] = 'no', [project('demo', 8069)]);
      await loadAndCheck({}, gridView: true);
    });

    test('loads the projects when every other value is bad', () async {
      await write({
        'themeMode': 1,
        'seedColor': 'teal',
        'locale': 3,
        'shortcuts': [1],
        'gridView': false,
      }, [
        project('demo', '8069')
      ]);
      await loadAndCheck({'theme', 'locale', 'shortcuts'});
    });

    test('completes when nothing can be loaded, and the projects appear on '
        'reload once the config can be read', () async {
      await write(validSettings(), [project('demo', 8069)]);
      io.wrapConfig = _DeniedFile.new;
      await loadAndCheck({'theme', 'locale', 'shortcuts', 'Odoo projects'},
          reason: 'Permission denied');

      io.wrapConfig = null;
      await isolated(container.read(odooProjectsProvider.notifier).reload);

      expect(container.read(odooProjectsProvider).hasError, isFalse);
      expect(projectNames(), ['demo']);
    });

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
      expect(
          await isolated(() =>
              container.read(odooProjectsProvider.notifier).addProject(added)),
          PatchResult.patched);

      expect(projectNames(), ['bad', 'new']);
      expect(jsonDecode(await config.readAsString()), {
        'settings': validSettings(),
        'projects': [bad, added.toJson()],
      });
      expect(StorageService.unreadableConfig.value, isNull);
      expect(temp.listSync().where((e) => e.path.contains('.corrupt-')),
          isEmpty);
    });
  });

  // A step of the start that fails must not keep the window from opening.
  group('attempt', () {
    for (final (how, step) in <(String, FutureOr<Object?> Function())>[
      ('at once', () => throw StateError('the reason')),
      ('later', () async => throw StateError('the reason')),
    ]) {
      test('a step that throws $how is logged, and the next one runs',
          () async {
        final done = <String>[];
        await isolated(() async {
          await attempt('do this', step);
          await attempt('do that', () => done.add('that'));
        });
        expect(done, ['that']);
        expect(io.log.lines.first, 'Cannot do this: Bad state: the reason');
        expect(io.log.lines.where((line) => line.startsWith('Cannot ')),
            hasLength(1));
      });
    }

    test('waits for the step', () async {
      final done = <String>[];
      Future<void> slow() async {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        done.add('this');
      }

      await isolated(() async {
        await attempt('do this', slow);
        done.add('next');
      });
      expect(done, ['this', 'next']);
      expect(io.log.lines, isEmpty);
    });

    test('watching a config whose folder cannot be reached', () async {
      final dir = Directory(p.join(temp.path, 'closed', 'config'))
        ..createSync(recursive: true);
      final closed = dir.parent.path;
      addTearDown(() => Process.runSync('chmod', ['700', closed]));
      expect(Process.runSync('chmod', ['000', closed]).exitCode, 0);
      io = _LoggingIO(dir.path, root: temp.path)..checkRedirected();
      addTearDown(StorageService.stopConfigWatcher);

      await isolated(() => attempt(
          'watch the config', () => StorageService.startConfigWatcher(() {})));

      expect(io.log.lines.first,
          allOf(startsWith('Cannot watch the config: '), contains(dir.path)));
    }, skip: Platform.isWindows); // no POSIX modes there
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
  test('refreshing profiles that cannot be read ends in an error, then recovers',
      () async {
    Future<void> writeProfile(Object dbPort) => config.writeAsString(jsonEncode({
          'profiles': [
            {'id': '1', 'name': 'demo', 'dbPort': dbPort},
          ],
        }));
    String shown() => container.read(profileProvider).when(
          loading: () => 'loading',
          error: (_, _) => 'error',
          data: (state) =>
              '${state.profiles.single.name} ${state.profiles.single.dbPort}',
        );
    Future<void> refresh() =>
        isolated(container.read(profileProvider.notifier).refresh);

    await writeProfile(5432);
    await isolated(() => container.read(profileProvider.future));
    expect(shown(), 'demo 5432');

    // Sai kiểu thì vẫn hiện (A19).
    await writeProfile('5433');
    await refresh();
    expect(shown(), 'demo 5433');

    io.wrapConfig = _DeniedFile.new;
    await refresh();
    expect(shown(), 'error');

    io.wrapConfig = null;
    await refresh();
    expect(shown(), 'demo 5433');
  });

  // Regression test cho bug A18: cửa sổ khác lưu bất cứ gì cũng làm danh sách
  // profile chớp về vòng quay.
  test('refreshing profiles keeps the shown list until the new one is there',
      () async {
    await config.writeAsString('{"profiles": [{"id": "1", "name": "old"}]}');
    await isolated(() => container.read(profileProvider.future));
    final states = <AsyncValue<ProfileState>>[];
    container.listen(profileProvider, (_, next) => states.add(next));

    await config.writeAsString('{"profiles": [{"id": "1", "name": "new"}]}');
    await isolated(container.read(profileProvider.notifier).refresh);

    expect(states.map((state) => state.isLoading), [false]);
    expect(states.single.requireValue.profiles.single.name, 'new');
  });
}
