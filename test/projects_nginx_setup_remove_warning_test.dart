// Regression test cho bug: setup/gỡ nginx mà reload lỗi thì app vẫn báo thành
// công. Nay hiện SnackBar đỏ `nginxNotFullyApplied`, và nginxSubdomain của
// project vẫn được lưu/xóa vì conf đã đổi thật. Màn hình bị gỡ giữa chừng cũng
// vẫn phải lưu, và xóa project mà dọn nginx lỗi thì vẫn xóa rồi báo.
//
// ── An toàn ──
// `NginxService.runCommand` luôn là bản giả. `IOOverrides.global` thay mọi
// `File`/`Directory` bằng bản giả trong bộ nhớ; path lạ ném lỗi và bị ghi vào
// `blocked`. Khi `ProjectInfoDialog` mở, `.vscode/launch.json` không bao giờ trả
// lời `exists()`, nên dialog không bao giờ tới bước hỏi docker/Postgres; test
// chỉ bật `answerLaunch` sau đó, ngay trước thao tác cần sửa odoo.conf.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/l10n/app_localizations.dart';
import 'package:odoo_auto_config/models/command_result.dart';
import 'package:odoo_auto_config/models/project_info.dart';
import 'package:odoo_auto_config/models/workspace_info.dart';
import 'package:odoo_auto_config/providers/odoo_projects_provider.dart';
import 'package:odoo_auto_config/providers/other_projects_provider.dart';
import 'package:odoo_auto_config/screens/odoo_projects/odoo_projects_screen.dart';
import 'package:odoo_auto_config/screens/odoo_projects/project_info_dialog.dart';
import 'package:odoo_auto_config/screens/other_projects/other_projects_screen.dart';
import 'package:odoo_auto_config/services/nginx_service.dart';
import 'package:odoo_auto_config/services/storage_service.dart';
import 'package:odoo_auto_config/templates/nginx_templates.dart';
import 'package:path/path.dart' as p;

const _projectPath = '/fixture/demo';
const _hostsLine = '127.0.0.1\tdemo.x.test\n';
const _confDir = '/fixture/conf.d';
final _nginxConf = p.join(_confDir, 'demo.conf');
final _odooConf = p.join(_projectPath, 'odoo.conf');
const _configFiles = ['odoo_auto_config.json', 'odoo_auto_config.json.tmp'];
final _launchPath = p.join(_projectPath, '.vscode', 'launch.json');

class _FakeFile extends Fake implements File {
  _FakeFile(this.path, this.files,
      {this.neverAnswers = false, this.deleteError, this.existsError});

  @override
  final String path;
  final Map<String, String> files;
  final bool neverAnswers;
  final Object? deleteError;
  final Object? existsError;

  @override
  Directory get parent => _FakeDirectory(p.dirname(path), files);

  @override
  Future<RandomAccessFile> open({FileMode mode = FileMode.read}) async =>
      _FakeLock();

  @override
  Future<bool> exists() async {
    if (neverAnswers) await Completer<void>().future;
    if (existsError case final error?) throw error;
    return files.containsKey(path);
  }

  @override
  bool existsSync() => files.containsKey(path);

  @override
  Future<File> create({bool recursive = false, bool exclusive = false}) async {
    files.putIfAbsent(path, () => '');
    return this;
  }

  @override
  Future<FileStat> stat() async => _FakeOwnerOnlyStat();

  @override
  Future<String> readAsString({Encoding encoding = utf8}) async => files[path]!;

  @override
  Future<Uint8List> readAsBytes() async => utf8.encode(await readAsString());

  @override
  Future<File> writeAsString(String contents,
      {FileMode mode = FileMode.write,
      Encoding encoding = utf8,
      bool flush = false}) async {
    files[path] = contents;
    return this;
  }

  @override
  Future<FileSystemEntity> delete({bool recursive = false}) async {
    if (deleteError case final error?) throw error;
    files.remove(path);
    return this;
  }

  @override
  Future<File> rename(String newPath) async {
    files[newPath] = files.remove(path)!;
    return _FakeFile(newPath, files);
  }
}

/// Quyền 600, để `StorageService` không chạy `chmod` thật.
class _FakeOwnerOnlyStat extends Fake implements FileStat {
  @override
  int get mode => 0x180;
}

/// Khóa file của `StorageService`.
class _FakeLock extends Fake implements RandomAccessFile {
  @override
  Future<RandomAccessFile> lock(
          [FileLock mode = FileLock.exclusive,
          int start = 0,
          int end = -1]) async =>
      this;

  @override
  Future<RandomAccessFile> unlock([int start = 0, int end = -1]) async => this;

  @override
  Future<void> close() async {}
}

class _FakeDirectory extends Fake implements Directory {
  _FakeDirectory(this.path, this.files);

  @override
  final String path;
  final Map<String, String> files;

  @override
  Future<bool> exists() async => path == _confDir;

  @override
  bool existsSync() => path == _confDir;

  @override
  Future<Directory> create({bool recursive = false}) async => this;

  @override
  Stream<FileSystemEntity> list(
          {bool recursive = false, bool followLinks = true}) =>
      Stream.fromIterable([
        for (final file in files.keys)
          if (p.dirname(file) == path) _FakeFile(file, files),
      ]);
}

base class _MemoryIO extends IOOverrides {
  final files = <String, String>{};
  final blocked = <String>[];

  /// false = `launch.json` không bao giờ trả lời (giữ dialog xa docker).
  bool answerLaunch = false;

  /// Khác null = xóa nginx conf thì ném lỗi này.
  Object? nginxDeleteError;

  /// Khác null = hỏi nginx conf có tồn tại không thì ném lỗi này.
  Object? nginxExistsError;

  @override
  File createFile(String path) {
    final name = p.basename(path);
    if (_configFiles.contains(name) || name == 'hosts' || name == '.lock') {
      return _FakeFile(name, files);
    }
    if (path == _launchPath) {
      return _FakeFile(path, files, neverAnswers: !answerLaunch);
    }
    if (path == _nginxConf) {
      return _FakeFile(path, files,
          deleteError: nginxDeleteError, existsError: nginxExistsError);
    }
    if (name == 'docker' || p.isWithin('/fixture', path)) {
      return _FakeFile(path, files);
    }
    blocked.add(path);
    throw StateError('File bị chặn trong test: $path');
  }

  @override
  Directory createDirectory(String path) {
    if (p.isWithin('/fixture', path)) return _FakeDirectory(path, files);
    blocked.add(path);
    throw StateError('Directory bị chặn trong test: $path');
  }

  /// `FileSystemEntity.isLink` thật không bao giờ xong trong FakeAsync.
  @override
  Future<FileSystemEntityType> fseGetType(String path, bool followLinks) async {
    if (_configFiles.contains(path)) return FileSystemEntityType.file;
    blocked.add(path);
    throw StateError('Path bị chặn trong test: $path');
  }
}

class _FakeOdooNotifier extends OdooProjectsNotifier {
  _FakeOdooNotifier(this.projects, this.updates, this.result);

  final List<ProjectInfo> projects;
  final List<ProjectInfo> updates;
  final PatchResult result;

  @override
  Future<OdooProjectsState> build() async =>
      OdooProjectsState(projects: projects, gridView: false);

  /// Không cửa sổ nào khác đổi file: đọc lại thì vẫn là những gì đã lưu.
  @override
  Future<void> reload() async {}

  @override
  Future<PatchResult> updateProject(
      ProjectInfo old, ProjectInfo updated) async {
    updates.add(updated);
    if (result != PatchResult.patched) return result;
    state = AsyncData(OdooProjectsState(projects: [updated], gridView: false));
    return result;
  }
}

class _FakeOtherNotifier extends OtherProjectsNotifier {
  _FakeOtherNotifier(this.workspaces, this.updates, this.result);

  final List<WorkspaceInfo> workspaces;
  final List<WorkspaceInfo> updates;
  final PatchResult result;

  @override
  Future<OtherProjectsState> build() async =>
      OtherProjectsState(workspaces: workspaces);

  @override
  Future<void> reloadList() async {} // như [_FakeOdooNotifier.reload]

  @override
  Future<PatchResult> updateWorkspace(
      WorkspaceInfo old, WorkspaceInfo updated) async {
    updates.add(updated);
    if (result != PatchResult.patched) return result;
    state = AsyncData(OtherProjectsState(workspaces: [updated]));
    return result;
  }
}

void main() {
  const ok = CommandResult(exitCode: 0, stdout: '', stderr: '');
  const reloadFailed =
      CommandResult(exitCode: 1, stdout: '', stderr: 'container is not running');
  const warning = 'Nginx config changed but not fully applied: '
      'nginx reload: container is not running';

  late _MemoryIO io;
  late CommandResult reloadResult;
  late List<String> commands;
  late List<ProjectInfo> odooUpdates;
  late List<WorkspaceInfo> otherUpdates;
  late ValueNotifier<bool> showScreen;

  /// Kết quả của các lần lưu project/workspace.
  late PatchResult saveResult;

  /// Lệnh ('hosts' hoặc 'reload') phải chờ gate của nó, nếu có.
  late Map<String, Completer<void>> gates;

  setUp(() {
    showScreen = ValueNotifier(true);
    gates = {};
    saveResult = PatchResult.patched;
    io = _MemoryIO();
    io.files['odoo_auto_config.json'] = jsonEncode({
      // Dùng cho nhóm xóa, nơi StorageService thật chạy trên file giả.
      for (final key in ['projects', 'workspaces'])
        key: [
          for (final path in [_projectPath, '/fixture/keep'])
            {
              'name': p.basename(path),
              'path': path,
              'type': 'react',
            },
        ],
      'settings': {
        'nginx': {
          'confDir': _confDir,
          'domainSuffix': '.x.test',
          'containerName': 'nginx-test',
        },
      },
    });
    io.files['hosts'] = '127.0.0.1\tlocalhost\n';
    reloadResult = ok;
    commands = [];
    odooUpdates = [];
    otherUpdates = [];

    final original = NginxService.runCommand;
    addTearDown(() => NginxService.runCommand = original);
    NginxService.runCommand = (executable, args) async {
      final kind = args.contains('reload') ? 'reload' : 'hosts';
      commands.add(kind);
      await gates[kind]?.future;
      if (kind == 'reload') return reloadResult;
      // Lệnh sửa hosts thành công: thêm dòng nếu chưa có, xóa nếu đã có.
      final old = io.files['hosts']!;
      io.files['hosts'] = old.contains(_hostsLine)
          ? old.replaceAll(_hostsLine, '')
          : '$old$_hostsLine';
      return ok;
    };
    // Bản thật chạy `sh`: `IOOverrides` không chặn được, nên nó sẽ tạo file thật.
    final originalCreate = StorageService.createPrivateFile;
    addTearDown(() => StorageService.createPrivateFile = originalCreate);
    StorageService.createPrivateFile = (path) async => io.files[path] = '';
    IOOverrides.global = io;
  });

  tearDown(() {
    IOOverrides.global = null;
    showScreen.dispose();
  });

  Future<void> pumpScreen(WidgetTester tester, Widget screen,
      {List<ProjectInfo> projects = const [],
      List<WorkspaceInfo> workspaces = const []}) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        odooProjectsProvider
            .overrideWith(() =>
                _FakeOdooNotifier(projects, odooUpdates, saveResult)),
        otherProjectsProvider
            .overrideWith(() =>
                _FakeOtherNotifier(workspaces, otherUpdates, saveResult)),
      ],
      child: MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: ValueListenableBuilder(
            valueListenable: showScreen,
            builder: (_, show, _) => show ? screen : const SizedBox(),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  /// Lưu liên kết nginx của mục ở [path] trong [section] của file config: gỡ và
  /// xóa đều đọc file để biết ai đang dùng conf nào.
  void linkInConfig(String section, String path, String subdomain) {
    final config =
        jsonDecode(io.files['odoo_auto_config.json']!) as Map<String, dynamic>;
    ((config[section] as List).singleWhere((e) => (e as Map)['path'] == path)
        as Map)['nginxSubdomain'] = subdomain;
    io.files['odoo_auto_config.json'] = jsonEncode(config);
  }

  /// Project đã có nginx thì conf (đúng như app tự ghi), dòng hosts và liên kết
  /// của nó cũng đang có.
  void arrangeNginx(String section, String? subdomain) {
    if (subdomain == null) return;
    linkInConfig(section, _projectPath, subdomain);
    io.files[_nginxConf] = section == 'projects'
        ? NginxTemplates.odooConf(
            domain: 'demo.x.test', httpPort: 8069, longpollingPort: 8072)
        : NginxTemplates.genericConf(domain: 'demo.x.test', port: 3000);
    io.files['hosts'] = '${io.files['hosts']}$_hostsLine';
  }

  Future<void> showOdoo(WidgetTester tester, {String? nginxSubdomain}) {
    arrangeNginx('projects', nginxSubdomain);
    return pumpScreen(tester, const OdooProjectsScreen(), projects: [
      ProjectInfo(
        name: 'demo',
        path: _projectPath,
        description: '',
        httpPort: 8069,
        longpollingPort: 8072,
        createdAt: '2026-01-01',
        nginxSubdomain: nginxSubdomain,
      ),
    ]);
  }

  Future<void> showOther(WidgetTester tester, {String? nginxSubdomain}) {
    arrangeNginx('workspaces', nginxSubdomain);
    return pumpScreen(tester, const OtherProjectsScreen(), workspaces: [
      WorkspaceInfo(
        name: 'demo',
        path: _projectPath,
        type: 'react',
        description: '',
        createdAt: '2026-01-01',
        port: 3000,
        nginxSubdomain: nginxSubdomain,
      ),
    ]);
  }

  Future<void> openOdoo(WidgetTester tester, {String? nginxSubdomain}) async {
    await showOdoo(tester, nginxSubdomain: nginxSubdomain);
    await tester.tap(find.byIcon(Icons.info_outline));
    await tester.pumpAndSettle();
    await tester.tap(find.text(
        nginxSubdomain == null ? 'Setup Nginx' : 'Remove Nginx'));
    await tester.pumpAndSettle();
  }

  Future<void> openOther(WidgetTester tester, {String? nginxSubdomain}) async {
    await showOther(tester, nginxSubdomain: nginxSubdomain);
    await tester.tap(find.byIcon(Icons.dns));
    await tester.pumpAndSettle();
  }

  /// Bấm nút xác nhận trong dialog setup/gỡ rồi chờ xong.
  Future<void> confirm(WidgetTester tester, String label) async {
    await tester.tap(find.widgetWithText(FilledButton, label));
    await tester.pumpAndSettle();
    expect(io.blocked, isEmpty);
  }

  void expectSnackBar(WidgetTester tester, String text, {required bool red}) {
    expect(
        find.descendant(of: find.byType(SnackBar), matching: find.text(text)),
        findsOneWidget);
    expect(tester.widget<SnackBar>(find.byType(SnackBar)).backgroundColor,
        red ? Colors.red : isNull);
  }

  /// Bấm nút xóa của mục duy nhất rồi xác nhận; notifier và StorageService đều
  /// là bản thật.
  Future<void> deleteItem(WidgetTester tester,
      {Future<void> Function()? whileRunning}) async {
    await tester.tap(find.byIcon(Icons.delete));
    await tester.pumpAndSettle();
    await confirm(tester, 'Delete');
    await whileRunning?.call();
    // `StorageService._lock` là static: future của nó gắn với zone đã tạo ra
    // nó, nên test sau sẽ treo nếu nó nằm lại trong FakeAsync của test này. Vì
    // vậy lần khóa cuối luôn được tạo ở root zone, và ở đây phải cho root zone
    // chạy để lần khóa của test này đi tiếp.
    for (var i = 0; i < 3; i++) {
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pumpAndSettle();
    }
    final relock =
        Zone.root.run(() => StorageService.removeProject('/khong-ton-tai'));
    await tester.pump();
    await tester.runAsync(() => relock);
  }

  List<String> storedPaths(String key) => [
        for (final item in (jsonDecode(io.files['odoo_auto_config.json']!)
            as Map<String, dynamic>)[key] as List)
          (item as Map<String, dynamic>)['path'] as String,
      ];

  for (final (name, show, open, savedSubdomains, storageKey) in [
    (
      'OdooProjectsScreen',
      showOdoo,
      openOdoo,
      () => odooUpdates.map((u) => u.nginxSubdomain),
      'projects',
    ),
    (
      'OtherProjectsScreen',
      showOther,
      openOther,
      () => otherUpdates.map((u) => u.nginxSubdomain),
      'workspaces',
    ),
  ]) {
    group(name, () {
      for (final removing in [false, true]) {
        for (final step in ['hosts', 'reload']) {
          testWidgets(
              '${removing ? 'gỡ' : 'setup'}: màn hình bị gỡ khi đang chạy '
              '$step → vẫn lưu, không crash', (tester) async {
            final gate = gates[step] = Completer<void>();
            await open(tester, nginxSubdomain: removing ? 'demo' : null);
            await confirm(tester, removing ? 'Remove Nginx' : 'Setup Nginx');
            expect(commands.last, step);
            expect(savedSubdomains(), isEmpty);

            showScreen.value = false;
            await tester.pumpAndSettle();
            expect(find.byType(OdooProjectsScreen), findsNothing);
            expect(find.byType(OtherProjectsScreen), findsNothing);
            final logs = <String>[];
            final originalDebugPrint = debugPrint;
            debugPrint = (message, {wrapWidth}) => logs.add(message ?? '');
            gate.complete();
            await tester.pumpAndSettle();
            debugPrint = originalDebugPrint;

            expect(tester.takeException(), isNull);
            // Dùng `context` đã hủy thì rơi vào catch và bị log là thất bại.
            expect(logs, isEmpty);
            expect(commands, ['hosts', 'reload']);
            expect(savedSubdomains(), [removing ? null : 'demo']);
            expect(io.files.containsKey(_nginxConf), !removing);
          });
        }
      }

      for (final (outcome, arrange, message) in <(String, void Function(), String?)>[
        ('dọn được nginx → xóa, không báo gì', () {}, null),
        (
          'nginx reload lỗi → vẫn xóa, báo đỏ',
          () => reloadResult = reloadFailed,
          warning,
        ),
        (
          'dọn nginx ném lỗi → vẫn xóa, báo đỏ',
          () => io.nginxDeleteError = const FileSystemException('bị từ chối'),
          "Nginx error: FileSystemException: bị từ chối, path = ''",
        ),
      ]) {
        testWidgets('xóa khỏi danh sách: $outcome', (tester) async {
          arrange();
          await show(tester, nginxSubdomain: 'demo');
          await deleteItem(tester);

          expect(storedPaths(storageKey), ['/fixture/keep']);
          if (message == null) {
            expect(commands, ['hosts', 'reload']);
            expect(io.files.containsKey(_nginxConf), isFalse);
            expect(find.byType(SnackBar), findsNothing);
          } else {
            expectSnackBar(tester, message, red: true);
            // Chỉ một thông báo: không báo cả "lỗi" lẫn "chưa áp dụng hết".
            await tester.pump(const Duration(seconds: 5));
            await tester.pumpAndSettle();
            expect(find.byType(SnackBar), findsNothing);
          }
        });
      }

      testWidgets('xóa: màn hình bị gỡ khi đang reload lỗi → vẫn xóa, không crash',
          (tester) async {
        final gate = gates['reload'] = Completer<void>();
        reloadResult = reloadFailed;
        await show(tester, nginxSubdomain: 'demo');
        await deleteItem(tester, whileRunning: () async {
          expect(commands, ['hosts', 'reload']);
          expect(storedPaths(storageKey), hasLength(2));
          showScreen.value = false;
          await tester.pumpAndSettle();
          gate.complete();
          await tester.pumpAndSettle();
        });

        expect(tester.takeException(), isNull);
        expect(storedPaths(storageKey), ['/fixture/keep']);
      });

      // Setup xong rồi mới biết không lưu được: conf và dòng hosts đã có thật, nên
      // thông báo phải kể cả domain và cảnh báo của lần setup đó.
      const leftBehind =
          '\nNginx was already set up for demo.x.test and stays in place.';
      for (final (link, fails, details) in [
        (true, false, ''),
        (false, false, leftBehind),
        (false, true, '$leftBehind\n$warning'),
      ]) {
        testWidgets(
            '${link ? 'liên kết conf có sẵn' : 'setup'}: cửa sổ khác đã xóa mục '
            'này${fails ? ', reload lỗi' : ''} → báo đỏ thay cho thành công',
            (tester) async {
          io.files[p.join(_confDir, 'linked.conf')] = '# tự viết\n';
          if (fails) reloadResult = reloadFailed;
          saveResult = PatchResult.missing;
          await open(tester);
          if (link) {
            await tester.tap(find.text('linked'));
            await tester.pumpAndSettle();
          } else {
            await confirm(tester, 'Setup Nginx');
          }

          expect(savedSubdomains(), [link ? 'linked' : 'demo']);
          expectSnackBar(
              tester,
              'This item is no longer in the list, so the change was not saved. '
              'Another window may have removed it.$details',
              red: true);
          await tester.pump(const Duration(seconds: 5));
          await tester.pumpAndSettle();
          expect(find.byType(SnackBar), findsNothing);
        });
      }

      testWidgets('liên kết conf có sẵn: đổi tab khi dialog đang mở → vẫn lưu',
          (tester) async {
        io.files[p.join(_confDir, 'linked.conf')] = '# tự viết\n';
        await open(tester);
        showScreen.value = false;
        await tester.pumpAndSettle();
        await tester.tap(find.text('linked'));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(savedSubdomains(), ['linked']);
      });

      for (final fails in [true, false]) {
        final outcome = fails
            ? 'reload lỗi → vẫn lưu, cảnh báo đỏ thay cho thành công'
            : 'reload được → lưu, báo thành công';

        testWidgets('setup: $outcome', (tester) async {
          if (fails) reloadResult = reloadFailed;
          await open(tester);
          await confirm(tester, 'Setup Nginx');

          expect(commands, ['hosts', 'reload']);
          expect(io.files[_nginxConf], contains('demo.x.test'));
          expect(savedSubdomains(), ['demo']);
          expectSnackBar(
              tester, fails ? warning : 'Nginx configured: demo.x.test',
              red: fails);
        });

        testWidgets('gỡ: $outcome', (tester) async {
          if (fails) reloadResult = reloadFailed;
          await open(tester, nginxSubdomain: 'demo');
          await confirm(tester, 'Remove Nginx');

          expect(commands, ['hosts', 'reload']);
          expect(io.files, isNot(contains(_nginxConf)));
          expect(savedSubdomains(), [null]);
          expectSnackBar(tester, fails ? warning : 'Nginx removed: demo.x.test',
              red: fails);
        });

        testWidgets(
            'gỡ conf có phần viết tay${fails ? ', reload lỗi' : ''} → đổi tên '
            'conf, báo tên mới', (tester) async {
          if (fails) reloadResult = reloadFailed;
          await open(tester, nginxSubdomain: 'demo');
          final conf = '${io.files[_nginxConf]}# của tôi\n';
          io.files[_nginxConf] = conf;
          await confirm(tester, 'Remove Nginx');

          expect(io.files, isNot(contains(_nginxConf)));
          final kept = io.files.keys
              .singleWhere((path) => path.startsWith('$_nginxConf.removed-'));
          expect(io.files[kept], conf);
          expect(savedSubdomains(), [null]);
          expectSnackBar(
              tester,
              '${fails ? warning : 'Nginx removed: demo.x.test'}\n'
              'The config was not exactly what the app writes, so it was kept '
              'as ${p.basename(kept)} in the same folder.',
              red: fails);
        });
      }

      for (final other in ['projects', 'workspaces']) {
        testWidgets('gỡ khi một mục trong $other dùng chung conf → chỉ bỏ liên '
            'kết, báo là site vẫn chạy', (tester) async {
          linkInConfig(other, '/fixture/keep', 'demo');
          await open(tester, nginxSubdomain: 'demo');
          final conf = io.files[_nginxConf];
          final hosts = io.files['hosts'];
          await confirm(tester, 'Remove Nginx');

          expect(io.files[_nginxConf], conf);
          expect(io.files['hosts'], hosts);
          expect(commands, isEmpty);
          expect(savedSubdomains(), [null]);
          expectSnackBar(
              tester,
              'Unlinked. demo.x.test keeps running because another project uses '
              'the same Nginx config.',
              red: false);
        });

        testWidgets('xóa khỏi danh sách khi một mục trong $other dùng chung conf '
            '→ conf và site giữ nguyên, không báo gì', (tester) async {
          linkInConfig(other, '/fixture/keep', 'demo');
          await show(tester, nginxSubdomain: 'demo');
          final conf = io.files[_nginxConf];
          final hosts = io.files['hosts'];
          await deleteItem(tester);

          expect(storedPaths(storageKey), ['/fixture/keep']);
          expect(io.files[_nginxConf], conf);
          expect(io.files['hosts'], hosts);
          expect(commands, isEmpty);
          expect(find.byType(SnackBar), findsNothing);
        });
      }

      for (final fails in [false, true]) {
        testWidgets(
            'xóa khỏi danh sách, conf có phần viết tay${fails ? ', reload lỗi' : ''} '
            '→ báo tên file được giữ lại', (tester) async {
          if (fails) reloadResult = reloadFailed;
          await show(tester, nginxSubdomain: 'demo');
          final conf = '${io.files[_nginxConf]}# của tôi\n';
          io.files[_nginxConf] = conf;
          await deleteItem(tester);

          expect(storedPaths(storageKey), ['/fixture/keep']);
          expect(io.files, isNot(contains(_nginxConf)));
          final kept = io.files.keys
              .singleWhere((path) => path.startsWith('$_nginxConf.removed-'));
          expect(io.files[kept], conf);
          expectSnackBar(
              tester,
              '${fails ? warning : 'Nginx removed: demo.x.test'}\n'
              'The config was not exactly what the app writes, so it was kept '
              'as ${p.basename(kept)} in the same folder.',
              red: fails);
        });
      }

      testWidgets('setup: conf xuất hiện khi dialog đang mở → không ghi đè, '
          'không lưu', (tester) async {
        await open(tester);
        io.files[_nginxConf] = '# của tôi\n';
        await confirm(tester, 'Setup Nginx');

        expect(io.files[_nginxConf], '# của tôi\n');
        expect(io.files['hosts'], '127.0.0.1\tlocalhost\n');
        expect(commands, isEmpty);
        expect(savedSubdomains(), isEmpty);
        expectSnackBar(
            tester, 'Nginx error: Exception: $_nginxConf already exists',
            red: true);
      });
    });
  }

  testWidgets('OtherProjectsScreen setup reload lỗi vẫn lưu port đã nhập',
      (tester) async {
    reloadResult = reloadFailed;
    await openOther(tester);
    await tester.enterText(find.widgetWithText(TextField, '3000'), '3111');
    await tester.pumpAndSettle();
    await confirm(tester, 'Setup Nginx');

    expect(otherUpdates.single.port, 3111);
    expect(io.files[_nginxConf], contains('3111'));
  });

  // Regression test cho bug: sửa port ở Other Projects không cập nhật nginx conf.
  group('OtherProjectsScreen sửa workspace', () {
    String confWith(int port) => '# tự viết\nproxy_pass http://127.0.0.1:$port;\n';

    /// Mở dialog sửa, đổi tên và port rồi bấm Save.
    Future<void> editPort(WidgetTester tester, String port,
        {String? nginxSubdomain = 'demo', String? conf}) async {
      await showOther(tester, nginxSubdomain: nginxSubdomain);
      io.files[_nginxConf] = conf ?? confWith(3000);
      await tester.tap(find.byIcon(Icons.edit));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, 'demo'), 'tên mới');
      await tester.enterText(find.widgetWithText(TextField, '3000'), port);
      await confirm(tester, 'Save');
    }

    void expectWorkspaceSaved(int? port, {String? nginxSubdomain = 'demo'}) {
      expect(otherUpdates.map((u) => (u.name, u.port, u.nginxSubdomain)),
          [('tên mới', port, nginxSubdomain)]);
    }

    testWidgets('đổi port → sửa conf, reload, không báo lỗi', (tester) async {
      await editPort(tester, '3111');

      expectWorkspaceSaved(3111);
      expect(io.files[_nginxConf], confWith(3111));
      expect(commands, ['reload']);
      expect(find.byType(SnackBar), findsNothing);
    });

    for (final (name, port, saved, subdomain) in [
      ('port không đổi', '3000', 3000, 'demo'),
      ('xóa port', '', null, 'demo'),
      ('không có nginx', '3111', 3111, null),
    ]) {
      testWidgets('$name → lưu, không đụng tới nginx', (tester) async {
        await editPort(tester, port, nginxSubdomain: subdomain);

        expectWorkspaceSaved(saved, nginxSubdomain: subdomain);
        expect(io.files[_nginxConf], confWith(3000));
        expect(commands, isEmpty);
        expect(find.byType(SnackBar), findsNothing);
      });
    }

    testWidgets('reload lỗi → vẫn lưu, báo đỏ', (tester) async {
      reloadResult = reloadFailed;
      await editPort(tester, '3111');

      expectWorkspaceSaved(3111);
      expect(io.files[_nginxConf], confWith(3111));
      expectSnackBar(tester, warning, red: true);
    });

    testWidgets('không rõ phải thay port nào → vẫn lưu, báo đỏ, giữ conf',
        (tester) async {
      final conf = '${confWith(4000)}${confWith(5000)}';
      await editPort(tester, '3111', conf: conf);

      expectWorkspaceSaved(3111);
      expect(io.files[_nginxConf], conf);
      expect(commands, isEmpty);
      expectSnackBar(
          tester,
          'The project has the new port, but it is unclear which one to replace '
          'in demo.conf, so that file was not changed. Edit it yourself and '
          'reload Nginx. New port: 3111.',
          red: true);
    });

    testWidgets('màn hình bị gỡ khi đang reload lỗi → vẫn lưu, không crash',
        (tester) async {
      final gate = gates['reload'] = Completer<void>();
      reloadResult = reloadFailed;
      await editPort(tester, '3111');
      expect(commands, ['reload']);

      showScreen.value = false;
      await tester.pumpAndSettle();
      final logs = <String>[];
      final originalDebugPrint = debugPrint;
      debugPrint = (message, {wrapWidth}) => logs.add(message ?? '');
      gate.complete();
      await tester.pumpAndSettle();
      debugPrint = originalDebugPrint;

      expect(tester.takeException(), isNull);
      // Dùng `context` đã hủy thì rơi vào catch và bị log là cập nhật thất bại.
      expect(logs, [contains('not fully applied')]);
      expectWorkspaceSaved(3111);
      expect(find.byType(SnackBar), findsNothing);
    });
  });

  /// Mở dialog thông tin, đổi port 8069/8072 → 8169/8172 rồi lưu; dialog vẫn mở.
  Future<void> savePorts(WidgetTester tester,
      {String? nginxSubdomain, String? conf}) async {
    io.files[_odooConf] = 'http_port = 8069\nlongpolling_port = 8072\n';
    await showOdoo(tester, nginxSubdomain: nginxSubdomain);
    if (conf != null) io.files[_nginxConf] = conf;
    await tester.tap(find.byIcon(Icons.info_outline));
    await tester.pumpAndSettle();
    io.answerLaunch = true;
    await tester.tap(find.descendant(
        of: find.byType(ProjectInfoDialog), matching: find.byIcon(Icons.edit)));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, '8069'), '8169');
    await tester.enterText(find.widgetWithText(TextField, '8072'), '8172');
    await confirm(tester, 'Save');
  }

  // Regression test cho bug: đổi port project ghi đè conf bằng bản app tự tạo.
  testWidgets('lưu port khi conf là bản tự viết → chỉ port đổi',
      (tester) async {
    String conf(int http, int lp) => '# của tôi: 8069\n'
        'location / { proxy_pass http://127.0.0.1:$http; }\n'
        'location /longpolling/ { proxy_pass http://127.0.0.1:$lp; }\n'
        'location /static { root /srv; }\n';
    await savePorts(tester, nginxSubdomain: 'demo', conf: conf(8069, 8072));

    expect(io.files[_nginxConf], conf(8169, 8172));
    expect(commands, ['reload']);
    expect(odooUpdates.map((u) => (u.httpPort, u.longpollingPort)),
        [(8169, 8172)]);
  });

  testWidgets('lưu port khi không rõ phải thay port nào → vẫn lưu, báo đỏ, giữ '
      'conf', (tester) async {
    const conf = 'upstream odoo { server a:8069; server b:8079; }\n'
        'location / { proxy_pass http://odoo; }\n';
    await savePorts(tester, nginxSubdomain: 'demo', conf: conf);

    expect(io.files[_nginxConf], conf);
    expect(commands, isEmpty);
    expect(io.files[_odooConf], 'http_port = 8169\nlongpolling_port = 8172\n');
    expect(odooUpdates.map((u) => (u.httpPort, u.longpollingPort)),
        [(8169, 8172)]);
    expectSnackBar(
        tester,
        'The project has the new port, but it is unclear which one to replace '
        'in demo.conf, so that file was not changed. Edit it yourself and '
        'reload Nginx. New port: HTTP 8169, longpolling 8172.',
        red: true);
  });

  // Liên kết cũ giữ tên file, `my_demo`; site chạy ở `my-demo`.
  for (final (name, subdomain, arrange, domain) in <(
    String,
    String,
    void Function(),
    String
  )>[
    (
      'liên kết cũ my_demo → domain thật',
      'my_demo',
      () => io.files[p.join(_confDir, 'my_demo.conf')] =
          NginxTemplates.genericConf(domain: 'my-demo.x.test', port: 8069),
      'my-demo.x.test',
    ),
    ('không có conf → tên đã liên kết', 'gone', () {}, 'gone.x.test'),
    (
      'không vào được thư mục conf → tên đã liên kết',
      'demo',
      () => io.nginxExistsError = const FileSystemException('bị từ chối'),
      'demo.x.test',
    ),
  ]) {
    testWidgets('dialog thông tin, $name', (tester) async {
      await showOdoo(tester, nginxSubdomain: subdomain);
      arrange();
      await tester.tap(find.byIcon(Icons.info_outline));
      await tester.pumpAndSettle();

      // Ở đầu dialog và ở dòng Domain.
      expect(
          find.descendant(
              of: find.byType(ProjectInfoDialog),
              matching: find.text('https://$domain')),
          findsNWidgets(2));
      expect(tester.takeException(), isNull);
      expect(io.blocked, isEmpty);
    });
  }

  testWidgets('lưu port rồi Remove Nginx trong cùng dialog → giữ port mới',
      (tester) async {
    await savePorts(tester, nginxSubdomain: 'demo');
    await tester.tap(find.text('Remove Nginx'));
    await tester.pumpAndSettle();
    await confirm(tester, 'Remove Nginx');

    expect(io.files, isNot(contains(_nginxConf)));
    expect(
        odooUpdates
            .map((u) => (u.httpPort, u.longpollingPort, u.nginxSubdomain)),
        [(8169, 8172, 'demo'), (8169, 8172, null)]);
  });

  testWidgets('lưu port rồi Setup Nginx trong cùng dialog → dùng port mới',
      (tester) async {
    await savePorts(tester);
    expect(commands, isEmpty);

    await tester.tap(find.text('Setup Nginx'));
    await tester.pumpAndSettle();
    await confirm(tester, 'Setup Nginx');

    expect(
        io.files[_nginxConf],
        allOf(contains('8169'), contains('8172'), isNot(contains('8069')),
            isNot(contains('8072'))));
    expect(io.files[_odooConf], 'http_port = 8169\nlongpolling_port = 8172\n');
    expect(
        odooUpdates
            .map((u) => (u.httpPort, u.longpollingPort, u.nginxSubdomain)),
        [(8169, 8172, null), (8169, 8172, 'demo')]);
  });

  testWidgets('liên kết conf có sẵn, odoo.conf thiếu dòng port → vẫn cảnh báo',
      (tester) async {
    io.files[p.join(_confDir, 'linked.conf')] =
        'location / { proxy_pass http://127.0.0.1:8169; }\n'
        'location /longpolling/ { proxy_pass http://127.0.0.1:8172; }\n';
    io.files[_odooConf] = '[options]\nhttp_port = 8069\n';
    await openOdoo(tester);
    io.answerLaunch = true;
    await tester.tap(find.text('linked'));
    await tester.pumpAndSettle();

    expect(io.blocked, isEmpty);
    expect(commands, isEmpty);
    expect(io.files[_odooConf], '[options]\nhttp_port = 8169\n');
    expect(odooUpdates.single.nginxSubdomain, 'linked');
    expect(odooUpdates.single.longpollingPort, 8172);
    expectSnackBar(
        tester,
        'Port not updated: odoo.conf has no line for '
        'longpolling_port / gevent_port',
        red: true);
  });
}
