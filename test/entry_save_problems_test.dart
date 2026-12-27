// Regression test cho bug A2/A4: nhập một thư mục đã có trong danh sách thì ghi đè
// mục cũ, sửa một mục mà cửa sổ khác đã xóa thì đưa nó trở lại. Nay không lưu gì,
// tải lại danh sách và nói lý do. Đổi tab khi dialog đang mở thì vẫn phải lưu.
//
// Màn hình, provider và file đều là thật, trong thư mục tạm, xem
// `support/redirect_config_io.dart`; hộp thoại chọn thư mục là bản giả. Các project
// không có trên đĩa nên không có lệnh git nào chạy.

import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/l10n/app_localizations.dart';
import 'package:odoo_auto_config/models/command_result.dart';
import 'package:odoo_auto_config/providers/other_projects_provider.dart';
import 'package:odoo_auto_config/screens/odoo_projects/odoo_projects_screen.dart';
import 'package:odoo_auto_config/screens/other_projects/other_projects_screen.dart';
import 'package:odoo_auto_config/screens/profile/profile_screen.dart';
import 'package:odoo_auto_config/services/nginx_service.dart';
import 'package:odoo_auto_config/services/storage_service.dart';
import 'package:odoo_auto_config/widgets/clone_repository_dialog.dart';
import 'package:path/path.dart' as p;

import 'support/fake_folder_picker.dart';
import 'support/folders.dart';
import 'support/redirect_config_io.dart';
import 'support/widget_io.dart';

/// Notifier thật, thêm chỗ ghi lại repo nào được đo.
class _ObservedNotifier extends OtherProjectsNotifier {
  _ObservedNotifier(this.measured);

  final List<String> measured;

  @override
  Future<void> loadBranchStatus(String path) {
    measured.add(path);
    return super.loadBranchStatus(path);
  }
}

void main() {
  final l10n = lookupAppLocalizations(const Locale('en'));

  late Directory temp;
  late File config;
  late String demo;
  late String keep;
  late List<String> measured;
  late List<List<String>> commands;
  late ValueNotifier<bool> showScreen;

  setUp(() async {
    final created = await Directory.systemTemp.createTemp('oac_problems_');
    temp = Directory(await created.resolveSymbolicLinks());
    addTearDown(() => temp.delete(recursive: true));
    config = File(p.join(temp.path, configFileName));
    demo = p.join(temp.path, 'demo');
    keep = p.join(temp.path, 'keep');
    IOOverrides.global = RedirectConfigIO(temp.path)..checkRedirected();
    addTearDown(() => IOOverrides.global = null);
    measured = [];
    commands = [];
    final original = NginxService.runCommand;
    addTearDown(() => NginxService.runCommand = original);
    NginxService.runCommand = (_, args) async {
      commands.add(args);
      return const CommandResult(exitCode: 0, stdout: '', stderr: '');
    };
    // Báo cáo config hỏng là static, nên không được rơi sang test sau.
    addTearDown(StorageService.resetUnreadableConfig);
    showScreen = ValueNotifier(true);
    addTearDown(showScreen.dispose);
  });

  Map<String, Object?> entry(String path) => {
        'name': p.basename(path),
        'path': path,
        'type': 'Go',
        'nginxSubdomain': 'theirs',
        'unknown': 1,
      };

  void write(String key, List<Map<String, Object?>> entries) =>
      config.writeAsStringSync(jsonEncode({
        'settings': {'gridView': false},
        key: entries,
      }));

  List<Map<String, dynamic>> saved(String key) =>
      ((jsonDecode(config.readAsStringSync()) as Map)[key] as List).cast();

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }

  Future<void> open(WidgetTester tester, Widget screen, String name) async {
    tester.view.physicalSize = const Size(1600, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        otherProjectsProvider.overrideWith(() => _ObservedNotifier(measured)),
      ],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('en'),
        home: Scaffold(
          body: ValueListenableBuilder(
            valueListenable: showScreen,
            builder: (_, show, _) => show ? screen : const SizedBox(),
          ),
        ),
      ),
    ));
    await pumpUntil(tester, 'danh sách hiện ra',
        () => find.text(name).evaluate().isNotEmpty);
    // Các tùy chọn lọc được đọc riêng, sau danh sách.
    await savesDone();
    await tester.pump();
  }

  Future<void> expectProblem(WidgetTester tester, String message) async {
    await pumpUntil(tester, 'SnackBar',
        () => find.byType(SnackBar).evaluate().isNotEmpty);
    expect(
        find.descendant(
            of: find.byType(SnackBar), matching: find.text(message)),
        findsOneWidget);
    expect(tester.widget<SnackBar>(find.byType(SnackBar)).backgroundColor,
        Colors.red);
  }

  Finder inRow(String name, IconData icon) => find.descendant(
      of: find.ancestor(of: find.text(name), matching: find.byType(Card)),
      matching: find.byIcon(icon));

  /// Đổi sang tab khác trong lúc dialog đang mở.
  Future<void> leaveScreen(WidgetTester tester) async {
    showScreen.value = false;
    await tester.pump();
    expect(find.byType(AlertDialog), findsOneWidget);
  }

  /// Notifier xếp hàng lần lưu sau vài lần đọc file, nên chờ nhiều lượt.
  Future<void> letSavesFinish() async {
    for (var i = 0; i < 5; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await savesDone();
    }
  }

  Future<void> saveLeftScreen(WidgetTester tester, Finder button) async {
    await tap(tester, button);
    await letSavesFinish();
    await tester.pump();
    expect(tester.takeException(), isNull);
  }

  for (final (key, screen, importIcon) in <(String, Widget, IconData)>[
    ('projects', const OdooProjectsScreen(), Icons.download),
    ('workspaces', const OtherProjectsScreen(), Icons.add),
  ]) {
    group(key, () {
      final importButton = find.widgetWithText(FilledButton, l10n.import_);

      Future<void> pickFolder(WidgetTester tester) async {
        await tap(tester, find.widgetWithIcon(FilledButton, importIcon));
        await tap(
            tester,
            find.descendant(
                of: find.byType(AlertDialog),
                matching: find.byIcon(Icons.folder_open)));
        await pumpUntil(
            tester,
            'thư mục đã chọn',
            () =>
                tester
                    .widget<FilledButton>(find.descendant(
                        of: find.byType(AlertDialog), matching: importButton))
                    .onPressed !=
                null);
      }

      Finder confirmImport() => find.descendant(
          of: find.byType(AlertDialog), matching: importButton);

      testWidgets('the star of an entry another window removed says so',
          (tester) async {
        write(key, [entry(demo), entry(keep)]);
        late String before;
        await tester.runAsync(() async {
          await open(tester, screen, 'demo');
          write(key, [entry(keep)]);
          before = config.readAsStringSync();

          await tap(tester, inRow('demo', Icons.star_border));
          await expectProblem(tester, l10n.entryMissing);
        });

        expect(config.readAsStringSync(), before);
        expect(find.text('demo'), findsNothing);
        expect(find.text('keep'), findsOneWidget);
      });

      testWidgets('importing a folder another window listed says so',
          (tester) async {
        FilePicker.platform = FakeFolderPicker(demo);
        write(key, [entry(keep)]);
        late String before;
        await tester.runAsync(() async {
          await open(tester, screen, 'keep');
          write(key, [entry(keep), entry(demo)]);
          before = config.readAsStringSync();

          await pickFolder(tester);
          await tap(tester, confirmImport());
          await expectProblem(tester, l10n.entryPathTaken);
        });

        expect(config.readAsStringSync(), before);
        expect(find.text('demo'), findsOneWidget);
      });

      testWidgets('a folder imported after leaving the tab is saved',
          (tester) async {
        FilePicker.platform = FakeFolderPicker(demo);
        write(key, [entry(keep)]);
        await tester.runAsync(() async {
          await open(tester, screen, 'keep');
          await pickFolder(tester);
          await leaveScreen(tester);
          await saveLeftScreen(tester, confirmImport());
        });

        expect(saved(key).map((e) => e['path']), [keep, demo]);
      });
    });
  }

  testWidgets('an Odoo project whose folder cannot be deleted stays listed',
      (tester) async {
    fill(demo, {'addons/work.py': 'work'});
    lockFolder(p.join(demo, 'addons'));
    write('projects', [entry(demo)]);
    final before = config.readAsStringSync();
    await tester.runAsync(() async {
      await open(tester, const OdooProjectsScreen(), 'demo');
      await tap(tester, inRow('demo', Icons.delete));
      await tap(tester, find.byType(Checkbox));
      await tap(tester, find.widgetWithText(FilledButton, l10n.delete));
      await pumpUntil(tester, 'SnackBar',
          () => find.byType(SnackBar).evaluate().isNotEmpty);
      await letSavesFinish();
      await tester.pump();
    });

    expect(find.textContaining(l10n.failedToDelete('')), findsOneWidget);
    expect(tester.widget<SnackBar>(find.byType(SnackBar)).backgroundColor,
        Colors.red);
    // Cấu hình nginx của nó cũng được giữ lại.
    expect(commands, isEmpty);
    expect(config.readAsStringSync(), before);
    expect(find.text('demo'), findsOneWidget);
    expect(snapshot(demo), containsPair('addons/work.py', 'work'));
  });

  testWidgets('the import dialog suggests the next ports when a listed port has '
      'the wrong type', (tester) async {
    write('projects', [
      {...entry(keep), 'httpPort': '9001'},
      {...entry(demo), 'longpollingPort': '9005'},
    ]);
    await tester.runAsync(() async {
      await open(tester, const OdooProjectsScreen(), 'keep');
      await tap(tester, find.widgetWithIcon(FilledButton, Icons.download));
      await pumpUntil(tester, 'port được gợi ý',
          () => find.widgetWithText(TextField, '9006').evaluate().isNotEmpty);
    });

    expect(find.widgetWithText(TextField, '9007'), findsOneWidget);
  });

  group('OtherProjectsScreen', () {
    const key = 'workspaces';
    const screen = OtherProjectsScreen();
    final saveButton = find.widgetWithText(FilledButton, l10n.save);

    /// Mở dialog sửa của `demo` và đổi port, thứ kéo theo nginx.
    Future<void> openEdit(WidgetTester tester) async {
      await open(tester, screen, 'demo');
      await tap(tester, inRow('demo', Icons.edit));
      await tester.enterText(
          find.widgetWithText(TextField, l10n.wsPort), '3111');
    }

    /// Nginx mà được sửa thì báo lỗi "chưa cấu hình", xếp sau thông báo đang hiện.
    Future<void> expectNginxLeftAlone(WidgetTester tester) async {
      await letSavesFinish();
      tester
          .state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger))
          .removeCurrentSnackBar();
      await tester.pump();
      await tester.pump();
      expect(find.byType(SnackBar), findsNothing);
    }

    testWidgets('editing an entry another window removed says so, and leaves '
        'nginx alone', (tester) async {
      write(key, [entry(demo), entry(keep)]);
      late String before;
      await tester.runAsync(() async {
        await openEdit(tester);
        write(key, [entry(keep)]);
        before = config.readAsStringSync();
        await tap(tester, saveButton);
        await expectProblem(tester, l10n.entryMissing);
        await expectNginxLeftAlone(tester);
      });

      expect(config.readAsStringSync(), before);
      expect(find.text('demo'), findsNothing);
      expect(commands, isEmpty);
    });

    // Config hỏng đọc ra danh sách trống; đó không phải là "cửa sổ khác đã xóa".
    testWidgets('the star says that the config is unreadable', (tester) async {
      write(key, [entry(demo)]);
      await tester.runAsync(() async {
        await open(tester, screen, 'demo');
        config.writeAsStringSync('{ hỏng');
        await tap(tester, inRow('demo', Icons.star_border));
        await expectProblem(tester, l10n.entryConfigUnreadable);
      });

      expect(config.readAsStringSync(), '{ hỏng');
    });

    testWidgets('pointing an entry to a listed folder says so, and leaves the '
        'nginx of that folder alone', (tester) async {
      FilePicker.platform = FakeFolderPicker(keep);
      write(key, [entry(demo), entry(keep)]);
      final before = config.readAsStringSync();
      await tester.runAsync(() async {
        await openEdit(tester);
        await tap(tester, find.byIcon(Icons.folder_open));
        await tap(tester, saveButton);
        await expectProblem(tester, l10n.entryPathTaken);
        await expectNginxLeftAlone(tester);
      });

      expect(config.readAsStringSync(), before);
      expect(commands, isEmpty);
    });

    testWidgets('an edit saved after leaving the tab is kept', (tester) async {
      write(key, [entry(demo), entry(keep)]);
      await tester.runAsync(() async {
        await openEdit(tester);
        await leaveScreen(tester);
        await saveLeftScreen(tester, saveButton);
      });

      expect(saved(key), [
        {...entry(demo), 'port': 3111},
        entry(keep),
      ]);
    });

    testWidgets('a removal confirmed after leaving the tab is done',
        (tester) async {
      write(key, [entry(demo), entry(keep)]);
      await tester.runAsync(() async {
        await open(tester, screen, 'demo');
        await tap(tester, inRow('demo', Icons.delete));
        await leaveScreen(tester);
        await saveLeftScreen(
            tester, find.widgetWithText(FilledButton, l10n.delete));
      });

      expect(saved(key), [entry(keep)]);
    });

    /// Đóng dialog clone như khi clone xong; nút Clone chạy git thật.
    void finishClone(WidgetTester tester) => Navigator.pop(
        tester.element(find.byType(CloneRepositoryDialog)),
        CloneRepositoryResult(
            targetDir: demo,
            repoName: 'demo',
            detectedType: 'Go',
            description: ''));

    testWidgets('a clone finished after leaving the tab is listed',
        (tester) async {
      write(key, [entry(keep)]);
      await tester.runAsync(() async {
        await open(tester, screen, 'keep');
        await tap(tester, find.text('Clone Repo'));
        showScreen.value = false;
        await tester.pump();
        finishClone(tester);
        await letSavesFinish();
        await tester.pump();
      });

      expect(tester.takeException(), isNull);
      expect(saved(key).map((e) => e['path']), [keep, demo]);
    });

    for (final listed in [true, false]) {
      testWidgets(
          'cloning into a folder that is ${listed ? '' : 'not '}listed',
          (tester) async {
        write(key, [entry(keep), if (listed) entry(demo)]);
        final before = config.readAsStringSync();
        await tester.runAsync(() async {
          await open(tester, screen, 'keep');
          await tester.pump();
          measured.clear();
          await tap(tester, find.text('Clone Repo'));
          finishClone(tester);
          if (listed) {
            await expectProblem(tester, l10n.entryPathTaken);
          } else {
            await pumpUntil(
                tester,
                'thông báo thành công',
                () => find
                    .text(l10n.clonedAndAdded('demo'))
                    .evaluate()
                    .isNotEmpty);
          }
        });

        // Thư mục vừa được clone lại nên badge cũ của nó không còn đúng.
        expect(measured, [demo]);
        if (listed) {
          expect(config.readAsStringSync(), before);
        } else {
          expect(saved(key).map((e) => e['path']), [keep, demo]);
        }
      });
    }
  });

  group('ProfileScreen', () {
    const screen = ProfileScreen();
    final saveButton = find.widgetWithText(FilledButton, l10n.save);
    final one = {
      'id': '1',
      'name': 'one',
      'category': 'general',
      'dbPassword': 'old',
      'unknown': 1,
    };

    /// Mở dialog sửa của `one` và đổi tên thành `renamed`.
    Future<void> openEdit(WidgetTester tester) async {
      await open(tester, screen, 'one');
      await tap(tester, find.byIcon(Icons.edit));
      await pumpUntil(tester, 'dialog sửa',
          () => find.byType(AlertDialog).evaluate().isNotEmpty);
      await tester.enterText(find.widgetWithText(TextField, 'one'), 'renamed');
    }

    testWidgets('editing a profile another window removed says so',
        (tester) async {
      write('profiles', [one]);
      await tester.runAsync(() async {
        await openEdit(tester);
        write('profiles', []);
        await tap(tester, saveButton);
        await expectProblem(tester, l10n.entryMissing);
      });

      expect(saved('profiles'), isEmpty);
      expect(find.text('one'), findsNothing);
    });

    testWidgets('an edit saved after leaving the tab keeps what another window '
        'changed', (tester) async {
      write('profiles', [one]);
      await tester.runAsync(() async {
        await openEdit(tester);
        write('profiles', [
          {...one, 'dbPassword': 'new'},
        ]);
        await leaveScreen(tester);
        await saveLeftScreen(tester, saveButton);
      });

      expect(saved('profiles'), [
        {...one, 'dbPassword': 'new', 'name': 'renamed'},
      ]);
    });
  });
}
