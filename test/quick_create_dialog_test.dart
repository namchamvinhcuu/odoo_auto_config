// Regression test cho bug A5/A19: Quick Create ghi config mà không qua provider, nên
// đóng bằng ESC thì danh sách cũ, và cú bấm kế tiếp xóa mất subdomain vừa đặt; dialog
// đóng được giữa lúc cài nginx; port viết thành chữ làm dialog quay vòng mãi. Tạo
// vào thư mục của một project đã có thì ghi đè file của project đó (A1/C4/D2).
//
// Màn hình, provider và file đều là thật, trong thư mục tạm, xem
// `support/redirect_config_io.dart`. Mọi lệnh của `NginxService` là bản giả; lệnh
// duy nhất chạy thật là `chmod +x` trên script vừa tạo.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/l10n/app_localizations.dart';
import 'package:odoo_auto_config/models/command_result.dart';
import 'package:odoo_auto_config/models/profile.dart';
import 'package:odoo_auto_config/models/project_info.dart';
import 'package:odoo_auto_config/providers/odoo_projects_provider.dart';
import 'package:odoo_auto_config/screens/odoo_projects/odoo_projects_screen.dart';
import 'package:odoo_auto_config/screens/quick_create_screen.dart';
import 'package:odoo_auto_config/services/git_token_service.dart';
import 'package:odoo_auto_config/services/nginx_service.dart';
import 'package:odoo_auto_config/services/storage_service.dart';
import 'package:path/path.dart' as p;

import 'support/folders.dart';
import 'support/mapped_config_io.dart';
import 'support/redirect_config_io.dart';
import 'support/widget_io.dart';

/// Notifier thật; [beforeAdd] và [afterAdd] chạy ngay trước và sau khi project mới
/// được lưu.
class _ObservedNotifier extends OdooProjectsNotifier {
  _ObservedNotifier(this.beforeAdd, this.afterAdd);

  final void Function() beforeAdd;
  final void Function() afterAdd;

  @override
  Future<PatchResult> addProject(ProjectInfo project) async {
    beforeAdd();
    final result = await super.addProject(project);
    afterAdd();
    return result;
  }
}

/// The config file: a read waits for [gate], and then fails with [error].
class _GatedConfig extends ObservedFile {
  _GatedConfig(super.real);

  static Completer<void>? gate;
  static Object? error;
  static int waiting = 0;

  static void reset() {
    gate = null;
    error = null;
    waiting = 0;
  }

  @override
  Future<Uint8List> readAsBytes() async {
    if (gate case final gate? when !gate.isCompleted) {
      waiting++;
      await gate.future;
    }
    if (error case final error?) throw error;
    return super.readAsBytes();
  }
}

void main() {
  final l10n = lookupAppLocalizations(const Locale('en'));
  final dialog = find.byType(QuickCreateDialog);

  late Directory temp;
  late File config;
  late String baseDir;
  late String confDir;
  late String demo;
  late ProviderContainer container;
  late void Function() beforeAdd;
  late void Function() afterAdd;

  /// Path được chuyển đi chỗ khác, xem [MappedConfigIO.files].
  late Map<String, String> mapped;

  /// Lệnh reload nginx phải chờ gate này, nếu có.
  Completer<void>? reloadGate;
  const ok = CommandResult(exitCode: 0, stdout: '', stderr: '');
  late CommandResult reloadResult;

  /// File thật, để đọc ghi đồng bộ trong lúc `IOOverrides.global` đang bật.
  File disk(String path) {
    final io = IOOverrides.current;
    IOOverrides.global = null;
    try {
      return File(path);
    } finally {
      IOOverrides.global = io;
    }
  }

  Map<String, dynamic> saved() =>
      jsonDecode(config.readAsStringSync()) as Map<String, dynamic>;

  List<Map<String, dynamic>> savedProjects() =>
      (saved()['projects'] as List? ?? []).cast();

  /// Cửa sổ khác ghi danh sách project.
  void writeProjects(List<Map<String, dynamic>> projects) => config
      .writeAsStringSync(jsonEncode({...saved(), 'projects': projects}));

  List<ProjectInfo> shown() =>
      container.read(odooProjectsProvider).requireValue.projects;

  setUp(() async {
    final created = await Directory.systemTemp.createTemp('oac_quick_create_');
    temp = Directory(await created.resolveSymbolicLinks());
    addTearDown(() => temp.delete(recursive: true));
    config = File(p.join(temp.path, configFileName));
    baseDir = p.join(temp.path, 'projects');
    demo = p.join(baseDir, 'demo');
    confDir = p.join(temp.path, 'conf.d');
    Directory(baseDir).createSync();
    Directory(confDir).createSync();
    File(p.join(temp.path, 'hosts')).writeAsStringSync('127.0.0.1 localhost\n');
    config.writeAsStringSync(jsonEncode({
      'settings': {
        'gridView': false,
        'nginx': {
          'confDir': confDir,
          'domainSuffix': '.x.test',
          'containerName': 'nginx-test',
        },
      },
      'profiles': [
        const Profile(
                id: '1', name: 'dev', venvPath: '/v', odooBinPath: '/o/odoo-bin')
            .toJson(),
      ],
    }));

    // Dialog chỉ xem file token có tồn tại không: cho nó một chỗ trống.
    mapped = {
      ...nginxSystemFiles,
      GitTokenService.envFilePath: 'no-github.env',
    };
    IOOverrides.global = MappedConfigIO(temp.path, mapped)..checkRedirected();
    addTearDown(() => IOOverrides.global = null);

    reloadGate = null;
    reloadResult = ok;
    final original = NginxService.runCommand;
    addTearDown(() => NginxService.runCommand = original);
    NginxService.runCommand = (_, args) async {
      // Sửa hosts "thành công": thêm dòng của project vào file hosts tạm.
      if (!args.contains('reload')) {
        disk(p.join(temp.path, 'hosts'))
            .writeAsStringSync('127.0.0.1 demo.x.test\n');
      }
      if (!args.contains('reload')) return ok;
      await reloadGate?.future;
      return reloadResult;
    };

    beforeAdd = () {};
    afterAdd = () {};
    container = ProviderContainer(overrides: [
      odooProjectsProvider.overrideWith(
          () => _ObservedNotifier(() => beforeAdd(), () => afterAdd())),
    ]);
    addTearDown(container.dispose);
  });

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }

  Finder field(String label) => find.widgetWithText(TextField, label);

  String portShown(WidgetTester tester, String label) =>
      tester.widget<TextField>(field(label)).controller!.text;

  Future<void> showScreen(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1600, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('en'),
        home: const Scaffold(body: OdooProjectsScreen()),
      ),
    ));
    await pumpUntil(tester, 'danh sách project',
        () => container.read(odooProjectsProvider).hasValue);
  }

  /// Mở màn hình rồi mở Quick Create.
  Future<void> open(WidgetTester tester) async {
    await showScreen(tester);
    await tap(tester, find.widgetWithText(FilledButton, l10n.create));
    await pumpUntil(tester, 'form Quick Create',
        () => field(l10n.projectName).evaluate().isNotEmpty);
  }

  /// Điền form cho project [name] trong [base] rồi bấm Create Project.
  Future<void> create(WidgetTester tester,
      {String name = 'demo', String? base}) async {
    await tester.enterText(field(l10n.baseDirectory), base ?? baseDir);
    await tester.enterText(field(l10n.projectName), name);
    await tester.pump();
    await tap(tester, find.widgetWithText(FilledButton, l10n.createProject));
  }

  Future<void> createDone(WidgetTester tester) async {
    await create(tester);
    await pumpUntil(tester, 'project được tạo',
        () => find.text(l10n.done).evaluate().isNotEmpty);
  }

  Future<void> log(WidgetTester tester, String text) => pumpUntil(tester,
      'log "$text"', () => find.textContaining(text).evaluate().isNotEmpty);

  Finder closeButton() => find.descendant(
      of: dialog,
      matching: find.ancestor(
          of: find.byIcon(Icons.close), matching: find.byType(IconButton)));

  Future<void> pressEscape(WidgetTester tester) async {
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }

  /// Mở dialog nginx, rồi bấm [button] trong đó.
  Future<void> setUpNginx(WidgetTester tester, Finder button) async {
    await tap(tester, find.text(l10n.setupNginx));
    await pumpUntil(
        tester, 'dialog nginx', () => button.evaluate().isNotEmpty);
    await tap(tester, button);
  }

  final confirmSetup = find.descendant(
      of: find.byType(AlertDialog), matching: find.byType(FilledButton));

  for (final exists in [true, false]) {
    testWidgets(
        'a listed folder that ${exists ? 'exists' : 'is not on this disk'} is '
        'refused before anything is written', (tester) async {
      final conf = disk(p.join(demo, 'odoo.conf'));
      if (exists) {
        Directory(demo).createSync();
        conf.writeAsStringSync('; của người dùng\n');
      }

      late String before;
      await tester.runAsync(() async {
        await open(tester);
        // Cửa sổ khác thêm project này sau khi dialog đã mở.
        writeProjects([
          {
            'name': 'theirs',
            'path': demo,
            'httpPort': 9001,
            'longpollingPort': 9002,
            'nginxSubdomain': 'theirs',
          },
        ]);
        before = config.readAsStringSync();
        await create(tester);
        await log(tester, l10n.entryPathTaken);
      });

      expect(config.readAsStringSync(), before);
      expect(Directory(baseDir).listSync(recursive: true).map((e) => e.path),
          exists ? unorderedEquals([demo, conf.path]) : isEmpty);
      if (exists) expect(conf.readAsStringSync(), '; của người dùng\n');
      expect(find.text(l10n.done), findsNothing);
      // Sửa tên rồi thử lại được.
      expect(
          tester
              .widget<FilledButton>(
                  find.widgetWithText(FilledButton, l10n.createProject))
              .onPressed,
          isNotNull);
    });
  }

  testWidgets('a listed folder is refused when the base folder ends with //',
      (tester) async {
    writeProjects([
      {'name': 'theirs', 'path': demo},
    ]);
    final before = config.readAsStringSync();
    await tester.runAsync(() async {
      await open(tester);
      await create(tester, base: '$baseDir//');
      await log(tester, l10n.entryPathTaken);
    });

    expect(config.readAsStringSync(), before);
    expect(snapshot(baseDir), isEmpty);
  });

  testWidgets('an entry without a path does not count as listed',
      (tester) async {
    // Với `p.equals`, path trống là thư mục hiện tại.
    Directory(demo).createSync();
    final cwd = Directory.current;
    addTearDown(() => Directory.current = cwd);
    Directory.current = demo;
    writeProjects([
      {'name': 'no path'},
      {'name': 'empty path', 'path': ''},
    ]);
    await tester.runAsync(() async {
      await open(tester);
      await createDone(tester);
    });

    expect(savedProjects().last['path'], demo);
    expect(snapshot(demo), contains('odoo.conf'));
  });

  testWidgets('a folder with files that is not listed is refused, unchanged',
      (tester) async {
    final before = fill(demo, userFiles);
    await tester.runAsync(() async {
      await open(tester);
      await create(tester);
      await log(tester, '[ERROR] ${l10n.folderTaken(demo)}');
    });

    expect(snapshot(demo), before);
    expect(savedProjects(), isEmpty);
    expect(find.text(l10n.folderTakenUse(l10n.import_)), findsOneWidget);
    expect(find.text(l10n.done), findsNothing);
    expect(tester.widget<IconButton>(closeButton()).onPressed, isNotNull);
  });

  // Tên thứ hai trông như một thư mục chưa có, cho tới khi có `missing`.
  for (final name in ['..', 'missing/../demo']) {
    testWidgets('the name "$name" is refused before anything is written',
        (tester) async {
      fill(demo, userFiles);
      final before = snapshot(baseDir);
      await tester.runAsync(() async {
        await open(tester);
        await create(tester, name: name);
        await log(tester, '[ERROR] ${l10n.folderNameInvalid}');
      });

      expect(snapshot(baseDir), before);
      expect(savedProjects(), isEmpty);
      expect(
          tester
              .widget<FilledButton>(
                  find.widgetWithText(FilledButton, l10n.createProject))
              .onPressed,
          isNotNull);
    });
  }

  Future<void> createEnabled(WidgetTester tester) => pumpUntil(
      tester,
      'nút Create bật lại',
      () => find.text(l10n.createProject).evaluate().isNotEmpty);

  for (final exists in [false, true]) {
    testWidgets(
        'a failure after the folder is filled leaves '
        '${exists ? 'the empty folder that was there' : 'no folder'}, '
        'and a retry works', (tester) async {
      final source = p.join(temp.path, 'source');
      final sourceBefore = fill(source, {'odoo-bin': 'x', 'addons/a.py': 'a'});
      config.writeAsStringSync(jsonEncode({
        ...saved(),
        'profiles': [
          Profile(
                  id: '1',
                  name: 'dev',
                  venvPath: '/v',
                  odooBinPath: '/o/odoo-bin',
                  odooSourcePath: source)
              .toJson(),
        ],
      }));
      if (exists) fill(demo, {'.DS_Store': '\x00\x01'});
      final before = snapshot(baseDir);
      // Ghi README.md thì lỗi, sau khi link odoo và odoo.conf đã có.
      final readme = p.join(demo, 'README.md');
      mapped[readme] = 'no-such-dir/README.md';

      await tester.runAsync(() async {
        await open(tester);
        await create(tester);
        await log(tester, 'Rolled back: $demo');
        await createEnabled(tester);
        expect(find.textContaining('Written: ${p.join(demo, 'odoo.conf')}'),
            findsOneWidget);
        expect(find.textContaining('[ERROR] '), findsOneWidget);
        expect(find.text(l10n.done), findsNothing);
        expect(snapshot(baseDir), before);
        expect(snapshot(source), sourceBefore);
        expect(savedProjects(), isEmpty);

        mapped.remove(readme);
        await createDone(tester);
      });

      expect(savedProjects().single['path'], demo);
      expect(
          snapshot(demo),
          allOf(containsPair('odoo', '-> $source'), contains('README.md'),
              contains('ignore_repos.txt')));
      expect(snapshot(source), sourceBefore);
    });
  }

  // Gõ thừa dấu / ở cuối thư mục gốc: path được lưu phải là path dùng để dọn.
  for (final end in ['', '//']) {
    testWidgets(
        'a failure after the project was listed keeps its folder'
        '${end.isEmpty ? '' : ', also when the base folder ends with $end'}',
        (tester) async {
      afterAdd = () => throw StateError('after the save');
      await tester.runAsync(() async {
        await open(tester);
        await create(tester, base: '$baseDir$end');
        await log(tester, '[ERROR] Bad state: after the save');
        // Nút chỉ bật lại sau khi đã quyết định có dọn thư mục hay không.
        await createEnabled(tester);
      });

      expect(savedProjects().single['path'], demo);
      expect(snapshot(baseDir), contains('demo/odoo.conf'));
      expect(find.textContaining('Rolled back'), findsNothing);
    });
  }

  testWidgets('a failure while the config is unreadable keeps the folder, which '
      'may be listed', (tester) async {
    addTearDown(StorageService.resetUnreadableConfig);
    beforeAdd = () {
      config.writeAsStringSync('{"projects": [');
      throw StateError('before the save');
    };
    await tester.runAsync(() async {
      await open(tester);
      await create(tester);
      await log(tester, '[WARN] ${l10n.folderKept(demo)}');
      await createEnabled(tester);
    });

    expect(config.readAsStringSync(), '{"projects": [');
    expect(snapshot(demo), contains('odoo.conf'));
    expect(find.textContaining('Rolled back'), findsNothing);
  });

  // Regression test for C19: other users of the machine could read the password.
  testWidgets('odoo.conf has the password and only its owner can read it',
      (tester) async {
    const password = 'p@ss word'; // secret-allow
    config.writeAsStringSync(jsonEncode({
      ...saved(),
      'profiles': [
        const Profile(
                id: '1',
                name: 'dev',
                venvPath: '/v',
                odooBinPath: '/o/odoo-bin',
                dbPassword: password)
            .toJson(),
      ],
    }));
    await tester.runAsync(() async {
      await open(tester);
      await createDone(tester);
    });

    final conf = disk(p.join(demo, 'odoo.conf'));
    expect(
        const LineSplitter()
            .convert(conf.readAsStringSync())
            .map((line) => line.replaceAll(' = ', '=')),
        containsAll(['db_password=$password', 'http_port=8069']));
    expect((conf.statSync().mode & 0x1ff).toRadixString(8), '600');
  }, skip: Platform.isWindows); // no POSIX modes there

  // Regression test for A14: it turned for ever.
  testWidgets('a config that cannot be read is shown instead of the spinner',
      (tester) async {
    (IOOverrides.current! as MappedConfigIO).wrapConfig = _GatedConfig.new;
    addTearDown(_GatedConfig.reset);
    await tester.runAsync(() async {
      await showScreen(tester);
      _GatedConfig.error = const FileSystemException('Permission denied');
      await tap(tester, find.widgetWithText(FilledButton, l10n.create));
      await log(tester, '[ERROR] FileSystemException: Permission denied');
      expect(
          find.descendant(
              of: dialog, matching: find.byType(CircularProgressIndicator)),
          findsNothing);
      await tap(tester, closeButton());
    });
    expect(dialog, findsNothing);
    expect(tester.takeException(), isNull);
  });

  group('closing while the config is read throws nothing:', () {
    late Completer<void> gate;

    setUp(() {
      (IOOverrides.current! as MappedConfigIO).wrapConfig = _GatedConfig.new;
      addTearDown(_GatedConfig.reset);
      gate = Completer<void>();
    });

    /// ESC while a read waits, and then the rest of that read.
    Future<void> closeDuringRead(WidgetTester tester) async {
      await pumpUntil(tester, 'the read', () => _GatedConfig.waiting > 0);
      await pressEscape(tester);
      expect(dialog, findsNothing);
      gate.complete();
      // Enough for the dialog to go on, and for its error to reach the test.
      await Future<void>.delayed(const Duration(milliseconds: 300));
      await tester.pump();
      expect(tester.takeException(), isNull);
    }

    for (final fails in [false, true]) {
      testWidgets('at the start${fails ? ', and the read fails' : ''}',
          (tester) async {
        await tester.runAsync(() async {
          await showScreen(tester);
          _GatedConfig.gate = gate;
          if (fails) _GatedConfig.error = const FileSystemException('late');
          await tester.tap(find.widgetWithText(FilledButton, l10n.create));
          await closeDuringRead(tester);
        });
      });
    }

    testWidgets('while a typed port is checked', (tester) async {
      await tester.runAsync(() async {
        await open(tester);
        _GatedConfig.gate = gate;
        await tester.enterText(field(l10n.httpPort), '9100');
        await closeDuringRead(tester);
      });
    });

    testWidgets('while Create checks the ports, and nothing is created',
        (tester) async {
      await tester.runAsync(() async {
        await open(tester);
        writeProjects([
          {'name': 'theirs', 'path': '/theirs', 'httpPort': 8069},
        ]);
        _GatedConfig.gate = gate;
        await create(tester);
        await closeDuringRead(tester);
      });
      expect(snapshot(baseDir), isEmpty);
    });
  });

  testWidgets('a double click creates the project once', (tester) async {
    var added = 0;
    beforeAdd = () => added++;
    await tester.runAsync(() async {
      await open(tester);
      await tester.enterText(field(l10n.baseDirectory), baseDir);
      await tester.enterText(field(l10n.projectName), 'demo');
      await tester.pump();
      final button = find.widgetWithText(FilledButton, l10n.createProject);
      // Không vẽ lại ở giữa: nút chưa kịp tắt.
      await tester.tap(button);
      await tester.tap(button);
      await pumpUntil(tester, 'project được tạo',
          () => find.text(l10n.done).evaluate().isNotEmpty);
      await savesDone();
      await tester.pump();
    });

    expect(added, 1);
    expect(find.textContaining('[ERROR]'), findsNothing);
    expect(savedProjects().single['path'], demo);
    expect(snapshot(demo), contains('odoo.conf'));
  });

  for (final (name, close) in <(String, Future<void> Function(WidgetTester))>[
    ('ESC', pressEscape),
    ('the close button', (tester) => tap(tester, closeButton())),
  ]) {
    testWidgets('the list shows the new project after closing with $name',
        (tester) async {
      await tester.runAsync(() async {
        await open(tester);
        await createDone(tester);
        await close(tester);
      });

      expect(dialog, findsNothing);
      expect(
          find.descendant(
              of: find.byType(OdooProjectsScreen), matching: find.text('demo')),
          findsOneWidget);
      expect(savedProjects().map((project) => project['path']), [demo]);
      expect(disk(p.join(demo, 'odoo.conf')).existsSync(), isTrue);
    });
  }

  testWidgets('nginx setup cannot be closed, and its subdomain survives the '
      'next click in the list', (tester) async {
    await tester.runAsync(() async {
      final gate = reloadGate = Completer<void>();
      await open(tester);
      await createDone(tester);
      await setUpNginx(tester, confirmSetup);
      await pumpUntil(tester, 'conf được ghi',
          () => disk(p.join(confDir, 'demo.conf')).existsSync());

      expect(tester.widget<IconButton>(closeButton()).onPressed, isNull);
      await pressEscape(tester);
      expect(dialog, findsOneWidget);

      gate.complete();
      await log(tester, 'Nginx setup: demo.x.test');
      expect(shown().single.nginxSubdomain, 'demo');
      await pressEscape(tester);
      expect(dialog, findsNothing);

      await tap(
          tester,
          find.descendant(
              of: find.byType(Card), matching: find.byIcon(Icons.star_border)));
      await savesDone();
    });

    expect(savedProjects().single,
        allOf(containsPair('nginxSubdomain', 'demo'), containsPair('favourite', true)));
  });

  testWidgets('linking an nginx conf saves its subdomain and ports',
      (tester) async {
    disk(p.join(confDir, 'linked.conf'))
        .writeAsStringSync('location / { proxy_pass http://127.0.0.1:8169; }\n'
            'location /longpolling/ { proxy_pass http://127.0.0.1:8172; }\n');
    await tester.runAsync(() async {
      await open(tester);
      await createDone(tester);
      await setUpNginx(tester, find.text('linked'));
      await log(tester, 'Nginx linked: linked.x.test');
    });

    for (final project in [
      shown().single,
      ProjectInfo.fromJson(savedProjects().single),
    ]) {
      expect((project.nginxSubdomain, project.httpPort, project.longpollingPort),
          ('linked', 8169, 8172));
    }
    expect(disk(p.join(demo, 'odoo.conf')).readAsStringSync(),
        allOf(contains('8169'), contains('8172')));
    expect(tester.widget<IconButton>(closeButton()).onPressed, isNotNull);
  });

  // Setup thì conf và dòng hosts đã có thật: thông báo phải kể cả chúng.
  final leftBehind = '\n${l10n.nginxLeftBehind('demo.x.test')}';
  for (final (link, fails, details) in [
    (true, false, ''),
    (false, false, leftBehind),
    (
      false,
      true,
      '$leftBehind\n${l10n.nginxNotFullyApplied('nginx reload: no container')}'
    ),
  ]) {
    testWidgets(
        '${link ? 'linking' : 'setting up'} nginx for a project another window '
        'removed says so${fails ? ', with the warning of the setup' : ''}',
        (tester) async {
      if (link) {
        disk(p.join(confDir, 'linked.conf')).writeAsStringSync('# tự viết\n');
      }
      if (fails) {
        reloadResult = const CommandResult(
            exitCode: 1, stdout: '', stderr: 'no container');
      }
      await tester.runAsync(() async {
        await open(tester);
        await createDone(tester);
        writeProjects([]);

        await setUpNginx(tester, link ? find.text('linked') : confirmSetup);
        await log(tester, 'Nginx failed: ${l10n.entryMissing}$details');
      });
      if (link) {
        expect(find.textContaining('already set up'), findsNothing);
      }

      expect(savedProjects(), isEmpty);
      expect(shown(), isEmpty);
      expect(find.textContaining('Nginx setup: '), findsNothing);
      expect(find.textContaining('Nginx linked: '), findsNothing);
      expect(tester.widget<IconButton>(closeButton()).onPressed, isNotNull);
    });
  }

  testWidgets('a folder another window lists while the files are written is not '
      'reported as created', (tester) async {
    final theirs = {'name': 'theirs', 'path': demo, 'nginxSubdomain': 'theirs'};
    beforeAdd = () => writeProjects([theirs]);
    await tester.runAsync(() async {
      await open(tester);
      await create(tester);
      await log(tester, '[ERROR] ${l10n.entryPathTaken}');
      await createEnabled(tester);
    });

    expect(savedProjects(), [theirs]);
    // Thư mục giờ là của project kia.
    expect(snapshot(demo), contains('odoo.conf'));
    expect(find.text(l10n.done), findsNothing);
    expect(find.text(l10n.setupNginx), findsNothing);
    expect(tester.widget<IconButton>(closeButton()).onPressed, isNotNull);
  });

  testWidgets('suggests the next ports when a listed port has the wrong type',
      (tester) async {
    writeProjects([
      {'name': 'a', 'path': '${temp.path}/a', 'httpPort': '9001'},
      {'name': 'b', 'path': '${temp.path}/b', 'longpollingPort': '9005'},
    ]);
    await tester.runAsync(() => open(tester));

    expect(portShown(tester, l10n.httpPort), '9006');
    expect(portShown(tester, l10n.longpollingPort), '9007');
  });
}
