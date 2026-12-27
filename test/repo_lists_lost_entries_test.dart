// Regression test cho bug A2/A12 (B-M13): dialog lưu lại cả danh sách repo mà nó
// đang hiện, nên repo tạm không có trên đĩa, hoặc vừa được cửa sổ khác ghim, bị
// xóa khỏi config. Một thư mục con không đọc được làm mọi repo khác biến mất.
//
// Config và project nằm trong thư mục tạm, xem `support/redirect_config_io.dart`.
// Mọi lệnh git được thay bằng một lệnh chỉ báo lỗi, nên không chạm repo hay mạng.

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/l10n/app_localizations.dart';
import 'package:odoo_auto_config/screens/odoo_projects/selective_pull_dialog.dart';
import 'package:odoo_auto_config/screens/odoo_workspace/odoo_workspace_dialog.dart';
import 'package:odoo_auto_config/screens/odoo_workspace/publish_modules_dialog.dart';
import 'package:odoo_auto_config/screens/odoo_workspace/repo_tile.dart';
import 'package:odoo_auto_config/services/git_service.dart';
import 'package:odoo_auto_config/services/git_token_service.dart';
import 'package:odoo_auto_config/services/storage_service.dart';
import 'package:path/path.dart' as p;

import 'support/mapped_config_io.dart';
import 'support/redirect_config_io.dart';
import 'support/widget_io.dart';

void main() {
  final l10n = lookupAppLocalizations(const Locale('en'));

  late Directory temp;
  late File config;
  late String project;

  setUp(() async {
    final created = await Directory.systemTemp.createTemp('oac_repo_lists_');
    temp = Directory(await created.resolveSymbolicLinks());
    addTearDown(() => temp.delete(recursive: true));
    config = File(p.join(temp.path, configFileName));
    project = p.join(temp.path, 'project');
    await Directory(p.join(project, 'addons')).create(recursive: true);
    final io = RedirectConfigIO(temp.path)..checkRedirected();
    IOOverrides.global = io;
    addTearDown(() => IOOverrides.global = null);
    GitService.debugOverrideCachedGitPath('false');
    addTearDown(() => GitService.debugOverrideCachedGitPath(null));
  });

  void addRepo(String name) => Directory(p.join(project, 'addons', name, '.git'))
      .createSync(recursive: true);

  void saveSettings(Map<String, Object> settings) =>
      config.writeAsStringSync(jsonEncode({'settings': settings}));

  Map<String, dynamic> savedSettings() =>
      (jsonDecode(config.readAsStringSync()) as Map)['settings']
          as Map<String, dynamic>;

  /// Không đọc được cho tới hết test.
  void chmod(String mode, String path) {
    expect(Process.runSync('chmod', [mode, path]).exitCode, 0);
    addTearDown(() => Process.runSync('chmod', ['700', path]));
  }

  Future<void> open(WidgetTester tester, Widget dialog) async {
    tester.view.physicalSize = const Size(1600, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('en'),
      home: Scaffold(body: dialog),
    ));
    await pumpUntil(tester, 'dialog đọc xong',
        () => find.byType(CircularProgressIndicator).evaluate().isEmpty);
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.pump();
  }

  /// Chờ thao tác vừa rồi được lưu và vẽ xong.
  Future<void> settle(WidgetTester tester) async {
    await savesDone();
    await pumpUntil(tester, 'dialog cập nhật xong',
        () => find.byType(CircularProgressIndicator).evaluate().isEmpty);
    expect(tester.takeException(), isNull);
  }

  // Windows không có quyền POSIX.
  final skipModes = Platform.isWindows;

  group('OdooWorkspaceDialog', () {
    String pinsKey() => 'workspaceRepos_$project';
    String selectedKey() => 'workspaceSelected_$project';
    String repo(String name) => p.join('addons', name);
    Widget dialog() =>
        OdooWorkspaceDialog(projectName: 'demo', projectPath: project);

    Finder tile(String name) => find.ancestor(
        of: find.text(repo(name)), matching: find.byType(RepoTile));
    Finder inTile(String name, Finder what) =>
        find.descendant(of: tile(name), matching: what);

    for (final (name, act, pins, selected) in <(
      String,
      Future<void> Function(WidgetTester),
      List<String>,
      List<String>
    )>[
      (
        'pin',
        (tester) async {
          await tap(tester, find.byType(TextField));
          await tap(tester, find.text(repo('free')));
        },
        ['one', 'two', 'gone', 'elsewhere', 'free'],
        ['one', 'gone', 'elsewhere'],
      ),
      (
        'unpin',
        (tester) => tap(tester, inTile('one', find.byIcon(Icons.close))),
        ['two', 'gone', 'elsewhere'],
        ['gone', 'elsewhere'],
      ),
      (
        'select one',
        (tester) => tap(tester, inTile('two', find.byType(Checkbox))),
        ['one', 'two', 'gone', 'elsewhere'],
        ['one', 'gone', 'elsewhere', 'two'],
      ),
      (
        'deselect one',
        (tester) => tap(tester, inTile('one', find.byType(Checkbox))),
        ['one', 'two', 'gone', 'elsewhere'],
        ['gone', 'elsewhere'],
      ),
      (
        'select all',
        (tester) => tap(tester, find.text(l10n.gitSelectAll)),
        ['one', 'two', 'gone', 'elsewhere'],
        ['one', 'gone', 'elsewhere', 'two'],
      ),
      (
        'deselect all',
        (tester) async {
          await tap(tester, find.text(l10n.gitSelectAll));
          await tap(tester, find.text(l10n.gitDeselectAll));
        },
        ['one', 'two', 'gone', 'elsewhere'],
        ['gone', 'elsewhere'],
      ),
    ]) {
      testWidgets('$name keeps repos missing on disk or pinned elsewhere',
          (tester) async {
        ['one', 'two', 'free', 'elsewhere'].forEach(addRepo);
        saveSettings({
          pinsKey(): ['one', 'two', 'gone'].map(repo).toList(),
          selectedKey(): ['one', 'gone'].map(repo).toList(),
        });

        await tester.runAsync(() async {
          await open(tester, dialog());
          expect(find.byType(RepoTile), findsNWidgets(2));
          // Cửa sổ khác ghim và chọn thêm một repo.
          final settings = savedSettings();
          for (final names in settings.values) {
            (names as List).add(repo('elsewhere'));
          }
          saveSettings(settings.cast());

          await act(tester);
          await settle(tester);
        });

        expect(savedSettings(), {
          pinsKey(): pins.map(repo).toList(),
          selectedKey(): unorderedEquals(selected.map(repo)),
        });
      });
    }

    // Repo mới ghim được lưu ở cuối danh sách, nên thứ tự đã lưu không phải thứ tự
    // hiện. `Mid` viết hoa: sắp xếp phân biệt hoa thường sẽ đưa nó lên đầu.
    testWidgets('shows the pinned repos by name, whatever order was saved',
        (tester) async {
      final saved = ['zeta', 'Mid', 'alpha'];
      saved.forEach(addRepo);
      saveSettings({pinsKey(): saved.map(repo).toList()});

      await tester.runAsync(() => open(tester, dialog()));

      expect(
          tester
              .widgetList<RepoTile>(find.byType(RepoTile))
              .map((tile) => tile.repo.name),
          ['alpha', 'Mid', 'zeta'].map(repo));
    });

    // 000: không vào được (dữ liệu của Docker). 111: vào được, không liệt kê được.
    for (final mode in ['000', '111']) {
      for (final (where, folders) in [
        ('in the project', ['data']),
        // Thứ tự liệt kê không cố định, nên cần vài thư mục giữa các repo.
        ('next to the repos', [for (var i = 0; i < 4; i++) 'addons/data$i']),
      ]) {
        testWidgets('a folder with mode $mode $where hides no repo',
            (tester) async {
          final names = [for (var i = 0; i < 6; i++) 'repo$i'];
          names.forEach(addRepo);
          for (final folder in folders) {
            final path = p.join(project, folder);
            Directory(path).createSync();
            chmod(mode, path);
          }
          saveSettings({pinsKey(): names.map(repo).toList()});

          await tester.runAsync(() => open(tester, dialog()));

          expect(find.text('6 / 6'), findsOneWidget);
          expect(find.byType(SnackBar), findsNothing);
        }, skip: skipModes);
      }
    }

    testWidgets('says why when the project folder cannot be listed',
        (tester) async {
      saveSettings({
        pinsKey(): [repo('one')],
      });
      chmod('111', project);

      await tester.runAsync(() => open(tester, dialog()));

      expect(
          find.descendant(
              of: find.byType(SnackBar), matching: find.textContaining(project)),
          findsOneWidget);
    }, skip: skipModes);
  });

  group('SelectivePullDialog', () {
    String key() => 'selectivePull_$project';
    Widget dialog() =>
        SelectivePullDialog(projectName: 'demo', projectPath: project);

    for (final (name, act, selected) in <(
      String,
      Future<void> Function(WidgetTester),
      List<String>
    )>[
      (
        'select',
        (tester) async {
          await tap(tester, find.byType(TextField));
          await tap(tester, find.text('free'));
        },
        ['one', 'two', 'gone', 'elsewhere', 'free'],
      ),
      (
        'remove',
        (tester) => tap(
            tester,
            find.descendant(
                of: find.widgetWithText(ListTile, 'one'),
                matching: find.byIcon(Icons.close))),
        ['two', 'gone', 'elsewhere'],
      ),
      (
        'clear',
        (tester) => tap(tester, find.text(l10n.gitClearList)),
        ['gone', 'elsewhere'],
      ),
    ]) {
      testWidgets('$name keeps repos missing on disk or selected elsewhere',
          (tester) async {
        ['one', 'two', 'free', 'elsewhere'].forEach(addRepo);
        saveSettings({
          key(): ['one', 'two', 'gone'],
        });

        await tester.runAsync(() async {
          await open(tester, dialog());
          expect(find.text(l10n.gitSelectedRepos(2)), findsOneWidget);
          saveSettings({
            key(): ['one', 'two', 'gone', 'elsewhere'],
          });

          await act(tester);
          await settle(tester);
        });

        expect(savedSettings(), {key(): selected});
      });
    }

    testWidgets('a folder that cannot be opened hides no repo', (tester) async {
      ['one', 'two'].forEach(addRepo);
      final locked = p.join(project, 'addons', 'data');
      Directory(locked).createSync();
      chmod('000', locked);
      saveSettings({
        key(): ['one', 'two'],
      });

      await tester.runAsync(() => open(tester, dialog()));

      expect(find.text(l10n.gitSelectedRepos(2)), findsOneWidget);
    }, skip: skipModes);
  });

  testWidgets('PublishModulesDialog: a folder that cannot be opened hides no module',
      (tester) async {
    // Token giả nằm ngay trong script, nên dialog không cần ~/.secrets. Nếu nó vẫn
    // tìm tới đó thì bị chặn trước khi chạm đĩa.
    expect(() => File(GitTokenService.envFilePath), throwsStateError);
    final script = File(p.join(project, 'git-repositories.sh'));
    final locked = p.join(project, 'addons', 'data');
    for (final path in [
      p.join(project, 'addons', 'module_one'),
      p.join(project, 'addons', 'module_two'),
      locked,
    ]) {
      Directory(path).createSync();
    }
    chmod('000', locked);

    await tester.runAsync(() async {
      await script
          .writeAsString('ORG_NAME="demo-org"\nTOKEN="fake-token"\n');
      await open(tester, PublishModulesDialog(projectPath: project));
    });

    expect(
        tester
            .widgetList<ListTile>(find.byType(ListTile))
            .map((tile) => (tile.title! as Text).data),
        ['module_one', 'module_two']);
    expect(find.byIcon(Icons.error_outline), findsNothing);
  }, skip: skipModes);

  // Script mới không chứa token, và máy này không có ~/.secrets/github.env.
  for (final (name, accounts, modules, error) in [
    (
      'uses the token of the default account',
      [
        {'name': 'a', 'token': 'fake-token'},
      ],
      ['module_one'],
      findsNothing,
    ),
    ('says when no account has a token', <Object>[], <String>[], findsOneWidget),
  ]) {
    testWidgets('PublishModulesDialog: a script without a token $name',
        (tester) async {
      Directory(p.join(project, 'addons', 'module_one')).createSync();
      saveSettings({'gitAccounts': accounts});
      final script = File(p.join(project, 'git-repositories.sh'));
      IOOverrides.global = MappedConfigIO(
          temp.path, {GitTokenService.envFilePath: 'no-github.env'})
        ..checkRedirected();

      await tester.runAsync(() async {
        await script.writeAsString('ORG_NAME="demo-org"\n');
        await open(tester, PublishModulesDialog(projectPath: project));
      });

      expect(
          tester
              .widgetList<ListTile>(find.byType(ListTile))
              .map((tile) => (tile.title! as Text).data),
          modules);
      expect(find.text(l10n.publishModulesNoToken), error);
    });
  }

  test('git is replaced and the config is redirected', () async {
    expect(await GitService.gitPath, 'false');
    expect(await StorageService.loadSettings(), isEmpty);
  });
}
