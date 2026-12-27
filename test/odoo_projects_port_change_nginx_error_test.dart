// Regression test cho bug: đổi port project Odoo mà nginx conf không cập nhật
// được thì app im lặng (`catch (_) {}` trong `_updateNginxConf`), chỉ hiện
// "Saved". Fix: log bằng debugPrint và hiện SnackBar đỏ `nginxFailed`.
// `_updateOdooConf` có cùng lỗi khi ghi odoo.conf, sửa bằng `odooConfUpdateFailed`.
//
// ── An toàn ──
// Test bơm `OdooProjectsScreen` thật nên phải chặn mọi I/O ra máy đang chạy:
// - `IOOverrides.global` thay mọi `File` bằng bản giả trong bộ nhớ; file ngoài
//   danh sách cho phép thì ném lỗi và bị ghi vào `blocked`.
// - `ProjectInfoDialog` chờ dò path xong mới hỏi docker/Postgres. Lượt dò đó đọc
//   `.vscode/launch.json` ngay khi dialog mở; lúc ấy file giả không bao giờ trả
//   lời `exists()`, nên bước hỏi docker/Postgres không bao giờ chạy. Chỉ ngay
//   trước khi bấm Save, `answerLaunch` mới bật để `updatePorts` đọc được file.
// - Settings nginx mặc định không hợp lệ, nên `setupOdoo` dừng ở bước validate.
//   Nhóm "nginx hợp lệ" đi qua validate; `NginxService.runCommand` luôn là bản
//   giả ở mọi test, nên không có lệnh sửa hosts/reload thật nào chạy.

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
import 'package:odoo_auto_config/providers/odoo_projects_provider.dart';
import 'package:odoo_auto_config/screens/odoo_projects/odoo_projects_screen.dart';
import 'package:odoo_auto_config/screens/odoo_projects/project_info_dialog.dart';
import 'package:odoo_auto_config/services/nginx_service.dart';
import 'package:odoo_auto_config/services/storage_service.dart';
import 'package:odoo_auto_config/templates/nginx_templates.dart';
import 'package:path/path.dart' as p;

const _projectPath = '/fixture/demo';
final _confPath = p.join(_projectPath, 'odoo.conf');
final _launchPath = p.join(_projectPath, '.vscode', 'launch.json');
const _sharedConfPath = '/shared/odoo.conf';

class _FakeFile extends Fake implements File {
  _FakeFile({this.content, this.existsResult, this.onWrite, this.path = ''});

  @override
  final String path;

  final Future<String> Function()? content;
  final Future<void> Function(String contents)? onWrite;
  final Future<bool>? existsResult;

  @override
  Future<bool> exists() => existsResult ?? Future.value(content != null);

  @override
  bool existsSync() => content != null;

  @override
  Future<String> readAsString({Encoding encoding = utf8}) async =>
      content == null
          ? throw const PathNotFoundException(
              'missing.conf', OSError('No such file or directory', 2))
          : await content!();

  @override
  Future<Uint8List> readAsBytes() async => utf8.encode(await readAsString());

  @override
  Future<File> writeAsString(String contents,
      {FileMode mode = FileMode.write,
      Encoding encoding = utf8,
      bool flush = false}) async {
    await onWrite!(contents);
    return this;
  }
}

base class _BlockingIO extends IOOverrides {
  final blocked = <String>[];
  final requested = <String>[];

  /// Khi khác null, lần đọc config kế tiếp phải chờ gate này.
  Completer<void>? configGate;

  /// Nội dung `odoo.conf` trong bộ nhớ; null = file không tồn tại.
  String? conf;
  Object? confReadError;
  Object? confWriteError;
  Completer<void>? confWriteGate;

  /// Khác rỗng = settings nginx hợp lệ, `setupOdoo` đi qua bước validate.
  String domainSuffix = '';
  String? nginxConf;
  Object? nginxWriteError;

  /// false = `launch.json` không bao giờ trả lời (giữ dialog xa docker).
  bool answerLaunch = false;

  /// Args trong `launch.json`; null = file không tồn tại.
  List<String>? launchArgs;

  Future<String> _launch() async => jsonEncode({
        'configurations': [
          {'python': 'python3', 'program': 'odoo-bin', 'args': launchArgs},
        ],
      });

  Future<String> _readConf() async {
    if (confReadError case final error?) throw error;
    return conf!;
  }

  Future<void> _writeConf(String contents) async {
    await confWriteGate?.future;
    if (confWriteError case final error?) throw error;
    conf = contents;
  }

  Future<String> _config() async {
    await configGate?.future;
    return jsonEncode({
      'settings': {
        'nginx': {
          'confDir': '/fixture/conf.d',
          'domainSuffix': domainSuffix,
          'containerName': 'khong-ton-tai-nginx-test',
        },
      },
    });
  }

  @override
  File createFile(String path) {
    requested.add(path);
    if (p.basename(path) == 'odoo_auto_config.json') {
      return _FakeFile(content: _config);
    }
    if (path == _launchPath) {
      if (!answerLaunch) {
        return _FakeFile(existsResult: Completer<bool>().future);
      }
      return _FakeFile(content: launchArgs == null ? null : _launch);
    }
    // Chỉ đọc được: ghi vào đây là lỗi (onWrite null).
    if (path == _sharedConfPath) {
      return _FakeFile(content: () async => 'http_port = 8069\n');
    }
    if (path == _confPath && conf != null) {
      return _FakeFile(content: _readConf, onWrite: _writeConf);
    }
    if (p.isWithin(_projectPath, path)) return _FakeFile();
    // Mở dialog thông tin thì app tìm conf này để biết domain thật. Settings
    // không hợp lệ thì không được ghi vào nó (onWrite null).
    if (path == '/fixture/conf.d/demo.conf' && domainSuffix.isEmpty) {
      return _FakeFile();
    }
    if (domainSuffix.isNotEmpty) {
      if (path == '/fixture/conf.d/demo.conf') {
        // Chưa có nội dung = chưa có file, app sẽ tạo mới.
        return _FakeFile(
            path: path,
            content: nginxConf == null ? null : () async => nginxConf!,
            onWrite: (contents) async {
              if (nginxWriteError case final error?) throw error;
              nginxConf = contents;
            });
      }
      if (p.basename(path) == 'hosts') {
        return _FakeFile(content: () async => '127.0.0.1\tdemo$domainSuffix\n');
      }
      if (p.basename(path) == 'docker') return _FakeFile();
    }
    blocked.add(path);
    throw StateError('File bị chặn trong test: $path');
  }
}

class _FakeNotifier extends OdooProjectsNotifier {
  _FakeNotifier(this.project, this.onUpdate, this.result);

  final ProjectInfo project;
  final FutureOr<void> Function(ProjectInfo updated) onUpdate;
  final PatchResult Function() result;

  @override
  Future<OdooProjectsState> build() async =>
      OdooProjectsState(projects: [project], gridView: false);

  @override
  Future<PatchResult> updateProject(
      ProjectInfo old, ProjectInfo updated) async {
    await onUpdate(updated);
    if (result() != PatchResult.patched) return result();
    state = AsyncData(OdooProjectsState(projects: [updated], gridView: false));
    return PatchResult.patched;
  }
}

void main() {
  const nginxError =
      'Nginx error: Exception: Nginx settings not configured';
  final oldNginxConf = NginxTemplates.odooConf(
      domain: 'demo.x.test', httpPort: 8069, longpollingPort: 8072);

  late _BlockingIO io;
  late List<ProjectInfo> updates;
  late ValueNotifier<bool> showScreen;
  late Future<CommandResult> Function() runReload;
  late List<List<String>> commands;

  /// Kết quả của các lần lưu project.
  late PatchResult saveResult;

  setUp(() {
    io = _BlockingIO();
    saveResult = PatchResult.patched;
    updates = [];
    showScreen = ValueNotifier(true);
    commands = [];
    runReload =
        () async => const CommandResult(exitCode: 0, stdout: '', stderr: '');
    final originalRunCommand = NginxService.runCommand;
    addTearDown(() => NginxService.runCommand = originalRunCommand);
    NginxService.runCommand = (executable, args) {
      commands.add(args);
      return runReload();
    };
    IOOverrides.global = io;
  });

  tearDown(() {
    IOOverrides.global = null;
    showScreen.dispose();
  });

  ProjectInfo project({String? nginxSubdomain}) => ProjectInfo(
        name: 'demo',
        path: _projectPath,
        description: '',
        httpPort: 8069,
        longpollingPort: 8072,
        createdAt: '2026-01-01',
        nginxSubdomain: nginxSubdomain,
      );

  /// Trong dialog thông tin đang mở: Edit, nhập port rồi bấm Save.
  Future<void> editAndSave(WidgetTester tester, String httpPort, String lpPort,
      {Locale locale = const Locale('en'),
      Future<void> Function(Finder saveButton)? press}) async {
    final l10n = lookupAppLocalizations(locale);
    await tester.tap(find.descendant(
      of: find.byType(ProjectInfoDialog),
      matching: find.byIcon(Icons.edit),
    ));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.widgetWithText(TextField, l10n.httpPort), httpPort);
    await tester.enterText(
        find.widgetWithText(TextField, l10n.longpollingPort), lpPort);
    await (press ?? tester.tap)(find.widgetWithText(FilledButton, l10n.save));
    await tester.pumpAndSettle();
  }

  /// Mở màn hình → dialog thông tin → Edit, nhập port rồi bấm Save.
  Future<List<String>> savePort(
    WidgetTester tester,
    ProjectInfo proj, {
    String httpPort = '8169',
    String lpPort = '8072',
    Locale locale = const Locale('en'),
    FutureOr<void> Function()? onUpdate,
    Future<void> Function()? afterSave,
  }) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final logs = <String>[];
    final originalDebugPrint = debugPrint;
    debugPrint = (message, {wrapWidth}) => logs.add(message ?? '');
    try {
      await tester.pumpWidget(ProviderScope(
        overrides: [
          odooProjectsProvider.overrideWith(() => _FakeNotifier(proj, (u) {
                updates.add(u);
                return onUpdate?.call();
              }, () => saveResult)),
        ],
        child: MaterialApp(
          locale: locale,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: ValueListenableBuilder(
              valueListenable: showScreen,
              builder: (_, show, _) =>
                  show ? const OdooProjectsScreen() : const SizedBox(),
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.info_outline));
      await tester.pumpAndSettle();
      // Dialog đã đọc launch.json và kẹt ở đó, nên không bao giờ hỏi
      // docker/Postgres; từ đây file mới trả lời.
      expect(io.requested, contains(_launchPath));
      io.answerLaunch = true;
      await editAndSave(tester, httpPort, lpPort, locale: locale);
      await afterSave?.call();
    } finally {
      debugPrint = originalDebugPrint;
    }

    expect(io.blocked, isEmpty);
    return logs;
  }

  /// Chờ SnackBar hiện tại hết hạn để SnackBar kế trong hàng đợi hiện ra.
  Future<void> nextSnackBar(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
  }

  testWidgets('đổi port, cập nhật nginx lỗi → SnackBar đỏ và có log',
      (tester) async {
    final logs = await savePort(tester, project(nginxSubdomain: 'demo'));

    expect(updates.single.httpPort, 8169);
    expect(find.text(nginxError), findsOneWidget);
    expect(tester.widget<SnackBar>(find.byType(SnackBar)).backgroundColor,
        Colors.red);
    expect(
        logs,
        contains(allOf(contains('demo'),
            contains('Nginx settings not configured'))));

    // "Saved" của dialog xếp hàng sau, không thay thế thông báo lỗi.
    expect(find.text('Saved'), findsNothing);
    await nextSnackBar(tester);
    expect(find.text(nginxError), findsNothing);
    expect(find.text('Saved'), findsOneWidget);
  });

  testWidgets('project không có nginx → chỉ hiện "Saved"', (tester) async {
    final logs = await savePort(tester, project());

    expect(updates.single.httpPort, 8169);
    expect(find.textContaining('Nginx error'), findsNothing);
    expect(find.text('Saved'), findsOneWidget);
    expect(logs.where((l) => l.contains('nginx')), isEmpty);
  });

  testWidgets('có nginx nhưng port không đổi → chỉ hiện "Saved"',
      (tester) async {
    await savePort(tester, project(nginxSubdomain: 'demo'), httpPort: '8069');

    expect(updates, hasLength(1));
    expect(find.textContaining('Nginx error'), findsNothing);
    expect(find.text('Saved'), findsOneWidget);
  });

  testWidgets('màn hình đã unmount khi nginx lỗi → vẫn log, không crash',
      (tester) async {
    final gate = Completer<void>();
    final logs = await savePort(
      tester,
      project(nginxSubdomain: 'demo'),
      // Giữ `setupOdoo` ở bước đọc settings cho tới khi màn hình bị gỡ.
      onUpdate: () => io.configGate = gate,
      afterSave: () async {
        showScreen.value = false;
        await tester.pumpAndSettle();
        expect(find.byType(OdooProjectsScreen), findsNothing);
        gate.complete();
        await tester.pumpAndSettle();
      },
    );

    expect(tester.takeException(), isNull);
    expect(logs, contains(contains('Nginx settings not configured')));
    expect(find.textContaining('Nginx error'), findsNothing);
    expect(find.text('Saved'), findsOneWidget);
  });

  group('odoo.conf', () {
    const conf = '[options]\n'
        'admin_passwd = secret\n'
        'http_port = 8069\n'
        'longpolling_port = 8072\n'
        'workers = 2\n';
    const denied = FileSystemException('Permission denied', 'odoo.conf');
    final confError = 'Failed to update odoo.conf: $denied';

    for (final (name, arrange) in <(String, void Function())>[
      ('ghi', () => io.confWriteError = denied),
      ('đọc', () => io.confReadError = denied),
    ]) {
      // Odoo còn ở port cũ, nên nginx mà đổi port thì site chết.
      testWidgets('$name lỗi → SnackBar đỏ, có log, không đụng nginx',
          (tester) async {
        io.domainSuffix = '.x.test';
        io.nginxConf = oldNginxConf;
        io.conf = conf;
        arrange();

        final logs = await savePort(tester, project(nginxSubdomain: 'demo'));

        expect(find.text(confError), findsOneWidget);
        expect(tester.widget<SnackBar>(find.byType(SnackBar)).backgroundColor,
            Colors.red);
        expect(
            logs,
            contains(allOf(contains('odoo.conf'), contains(_projectPath),
                contains('Permission denied'))));
        expect(io.conf, conf);

        // Không có log lỗi nginx: nó không bị đụng tới, chứ không phải ghi hỏng.
        expect(logs.where((l) => l.contains('nginx')), isEmpty);
        expect(io.nginxConf, oldNginxConf);
        expect(commands, isEmpty);
        await nextSnackBar(tester);
        expect(find.text('Saved'), findsOneWidget);
      });
    }

    testWidgets('lỗi ghi hiện đúng câu tiếng Việt', (tester) async {
      io.conf = conf;
      io.confWriteError = denied;

      await savePort(tester, project(), locale: const Locale('vi'));

      expect(
          find.text('Không cập nhật được odoo.conf: $denied'), findsOneWidget);
    });

    testWidgets('màn hình đã unmount khi ghi lỗi → vẫn log, không crash',
        (tester) async {
      final gate = Completer<void>();
      io.conf = conf;
      io.confWriteError = denied;
      io.confWriteGate = gate;

      final logs = await savePort(tester, project(), afterSave: () async {
        showScreen.value = false;
        await tester.pumpAndSettle();
        expect(find.byType(OdooProjectsScreen), findsNothing);
        gate.complete();
        await tester.pumpAndSettle();
      });

      expect(tester.takeException(), isNull);
      expect(logs, contains(contains('Permission denied')));
      expect(find.text(confError), findsNothing);
      expect(find.text('Saved'), findsOneWidget);
    });

    for (final (name, http, lp, before, after) in [
      (
        'đổi cả hai port',
        '8169',
        '8172',
        conf,
        conf.replaceFirst('8069', '8169').replaceFirst('8072', '8172'),
      ),
      (
        'chỉ đổi longpolling port',
        '8069',
        '8172',
        conf,
        conf.replaceFirst('8072', '8172'),
      ),
      (
        'conf Odoo 20 giữ key gevent_port',
        '8169',
        '8172',
        '[options]\nhttp_port = 8069\ngevent_port = 8072\n',
        '[options]\nhttp_port = 8169\ngevent_port = 8172\n',
      ),
    ]) {
      testWidgets('$name → ghi đúng nội dung, không báo lỗi', (tester) async {
        io.conf = before;

        final logs = await savePort(tester, project(),
            httpPort: http, lpPort: lp);

        expect(io.conf, after);
        expect(find.text('Saved'), findsOneWidget);
        expect(find.textContaining('odoo.conf'), findsNothing);
        expect(logs.where((l) => l.contains('odoo.conf')), isEmpty);
      });
    }

    testWidgets('không có odoo.conf → không báo lỗi', (tester) async {
      final logs = await savePort(tester, project());

      expect(io.requested, contains(_confPath));
      expect(find.text('Saved'), findsOneWidget);
      expect(find.textContaining('odoo.conf'), findsNothing);
      expect(logs.where((l) => l.contains('odoo.conf')), isEmpty);
    });

    testWidgets('màn hình đã unmount khi thiếu dòng port → vẫn log, không crash',
        (tester) async {
      final gate = Completer<void>();
      io.conf = 'http_port = 8069\n';
      io.confWriteGate = gate;

      final logs = await savePort(tester, project(), lpPort: '8172',
          afterSave: () async {
        showScreen.value = false;
        await tester.pumpAndSettle();
        gate.complete();
        await tester.pumpAndSettle();
      });

      expect(tester.takeException(), isNull);
      expect(logs, contains(contains('has no line for')));
      expect(logs, isNot(contains(contains('update failed'))));
      expect(find.textContaining('Port not updated'), findsNothing);
    });

    for (final (name, before, after, keys) in [
      (
        'http_port',
        'longpolling_port = 8072\n',
        'longpolling_port = 8172\n',
        'http_port',
      ),
      (
        'longpolling',
        'http_port = 8069\n',
        'http_port = 8169\n',
        'longpolling_port / gevent_port',
      ),
      (
        'cả hai (chỉ có dòng comment)',
        ';http_port = 8069\n# gevent_port = 8072\n',
        ';http_port = 8069\n# gevent_port = 8072\n',
        'http_port, longpolling_port / gevent_port',
      ),
    ]) {
      testWidgets('đổi port nhưng thiếu dòng $name → cảnh báo đỏ, có log',
          (tester) async {
        io.conf = before;

        final logs = await savePort(tester, project(), lpPort: '8172');

        expect(io.conf, after);
        expect(find.text('Port not updated: odoo.conf has no line for $keys'),
            findsOneWidget);
        expect(tester.widget<SnackBar>(find.byType(SnackBar)).backgroundColor,
            Colors.red);
        expect(
            logs, contains(allOf(contains(_projectPath), contains('[$keys]'))));
        await nextSnackBar(tester);
        expect(find.text('Saved'), findsOneWidget);
      });
    }

    for (final (name, http, lp, before) in [
      ('longpolling', '8169', '8072', 'http_port = 8069\n'),
      ('http_port', '8069', '8172', 'gevent_port = 8072\n'),
    ]) {
      testWidgets('thiếu dòng $name nhưng port đó không đổi → không cảnh báo',
          (tester) async {
        io.conf = before;

        await savePort(tester, project(), httpPort: http, lpPort: lp);

        expect(io.conf, isNot(before));
        expect(find.textContaining('odoo.conf'), findsNothing);
        expect(find.text('Saved'), findsOneWidget);
      });
    }

    for (final (name, args, after, message) in [
      (
        '--http-port khác port mới',
        ['-c', 'odoo.conf', '--http-port', '9000'],
        conf.replaceFirst('8069', '8169'),
        'The server will still use port 9000: '
            'it is set in .vscode/launch.json',
      ),
      (
        'conf ngoài project',
        ['-c', _sharedConfPath],
        conf,
        'Port not updated: the server uses a conf outside the project folder, '
            'edit it by hand: $_sharedConfPath',
      ),
    ]) {
      testWidgets('launch.json có $name → báo đỏ, có log', (tester) async {
        io.conf = conf;
        io.launchArgs = args;

        final logs = await savePort(tester, project());

        expect(updates.single.httpPort, 8169);
        expect(io.conf, after);
        expect(find.text(message), findsOneWidget);
        expect(tester.widget<SnackBar>(find.byType(SnackBar)).backgroundColor,
            Colors.red);
        expect(
            logs,
            contains(allOf(contains(_projectPath),
                contains(RegExp('9000|$_sharedConfPath')))));
        // Chỉ một cảnh báo, không kèm "thiếu dòng port".
        await nextSnackBar(tester);
        expect(find.text('Saved'), findsOneWidget);
      });
    }

    testWidgets('launch.json: cả --http-port lẫn conf ngoài → báo cả hai',
        (tester) async {
      io.launchArgs = ['--config=$_sharedConfPath', '--http-port=9000'];

      await savePort(tester, project());

      expect(find.textContaining('will still use port 9000'), findsOneWidget);
      await nextSnackBar(tester);
      expect(find.textContaining(_sharedConfPath), findsOneWidget);
    });

    for (final (name, launchPort, http, lp, warned) in [
      ('trùng port mới → không cảnh báo', '8169', '8169', '8072', false),
      // Server không dùng HTTP port của project, dù lần lưu này không đổi nó.
      ('nhưng HTTP port không đổi → vẫn cảnh báo', '9000', '8069', '8172', true),
    ]) {
      testWidgets('launch.json có --http-port $name', (tester) async {
        io.conf = conf;
        io.launchArgs = ['-c', 'odoo.conf', '-p', launchPort];

        await savePort(tester, project(), httpPort: http, lpPort: lp);

        expect(io.conf, isNot(conf));
        if (warned) {
          expect(
              find.text('The server will still use port $launchPort: '
                  'it is set in .vscode/launch.json'),
              findsOneWidget);
          await nextSnackBar(tester);
        }
        expect(find.text('Saved'), findsOneWidget);
      });
    }
  });

  group('nhiều thao tác trong cùng một dialog', () {
    const conf = 'http_port = 8069\nlongpolling_port = 8072\n';

    setUp(() {
      io.domainSuffix = '.x.test';
      io.conf = conf;
    });

    testWidgets('lưu A→B→A → odoo.conf, nginx và project đều theo cả hai lần',
        (tester) async {
      await savePort(tester, project(nginxSubdomain: 'demo'), lpPort: '8172',
          afterSave: () async {
        expect(io.conf, 'http_port = 8169\nlongpolling_port = 8172\n');
        expect(io.nginxConf, allOf(contains('8169'), contains('8172')));

        await editAndSave(tester, '8069', '8072');
      });

      expect(io.conf, conf);
      expect(
          io.nginxConf,
          allOf(contains('8069'), contains('8072'), isNot(contains('8169')),
              isNot(contains('8172'))));
      expect(commands, hasLength(2));
      expect(updates.map((u) => (u.httpPort, u.longpollingPort)),
          [(8169, 8172), (8069, 8072)]);
      expect(updates.map((u) => u.nginxSubdomain), ['demo', 'demo']);
    });

    testWidgets('sau khi lưu, dialog hiện port mới', (tester) async {
      await savePort(tester, project(), lpPort: '8172');

      for (final (port, count) in [
        ('8169', findsOneWidget),
        ('8172', findsOneWidget),
        ('8069', findsNothing),
        ('8072', findsNothing),
      ]) {
        expect(
            find.descendant(
                of: find.byType(ProjectInfoDialog),
                matching: find.widgetWithText(SelectableText, port)),
            count);
      }
    });

    testWidgets('đổi DB sau khi lưu port → giữ port; lưu port tiếp → giữ DB',
        (tester) async {
      await savePort(
          tester,
          project(nginxSubdomain: 'demo').copyWith(favourite: true),
          afterSave: () async {
        // Gọi thẳng callback: đường qua UI phải hỏi Postgres thật.
        tester
            .widget<ProjectInfoDialog>(find.byType(ProjectInfoDialog))
            .onDbChanged('demo_db');
        await tester.pumpAndSettle();
        expect(updates.last.httpPort, 8169);
        expect(updates.last.dbName, 'demo_db');

        await editAndSave(tester, '8269', '8072');
      });

      expect(updates, hasLength(3));
      expect(updates.last.httpPort, 8269);
      expect(updates.last.dbName, 'demo_db');
      expect(updates.map((u) => u.nginxSubdomain), everyElement('demo'));
      expect(updates.map((u) => u.favourite), everyElement(isTrue));
    });
  });

  // Regression test cho bug: lần lưu đầu đã ghi nhận port mới, nên lưu lại sau
  // khi nginx/odoo.conf lỗi thì thấy "port không đổi" và bỏ qua, chỉ báo "Saved".
  group('lưu lại sau khi áp dụng port lỗi', () {
    const conf = 'http_port = 8069\nlongpolling_port = 8072\n';
    const newConf = 'http_port = 8169\nlongpolling_port = 8172\n';
    const denied = FileSystemException('Permission denied', 'demo.conf');
    const reloadFailed = CommandResult(
        exitCode: 1, stdout: '', stderr: 'container is not running');
    const reloadWarning = 'Nginx config changed but not fully applied: '
        'nginx reload: container is not running';

    setUp(() {
      io.domainSuffix = '.x.test';
      io.conf = conf;
    });

    /// Đọc hết hàng đợi SnackBar; mọi câu trừ "Saved" phải có nền đỏ.
    Future<List<String>> drainMessages(WidgetTester tester) async {
      final messages = <String>[];
      while (find.byType(SnackBar).evaluate().isNotEmpty) {
        final bar = tester.widget<SnackBar>(find.byType(SnackBar));
        final text = (bar.content as Text).data!;
        messages.add(text);
        expect(bar.backgroundColor, text == 'Saved' ? isNull : Colors.red);
        await nextSnackBar(tester);
      }
      return messages;
    }

    for (final (name, arrange, message, reloads) in <(
      String,
      void Function(),
      String,
      List<int>
    )>[
      (
        'nginx reload lỗi',
        () => runReload = () async => reloadFailed,
        reloadWarning,
        [1, 2, 2],
      ),
      (
        'không ghi được nginx conf',
        () => io.nginxWriteError = denied,
        'Nginx error: $denied',
        [0, 1, 1],
      ),
      (
        'không ghi được odoo.conf',
        () => io.confWriteError = denied,
        'Failed to update odoo.conf: $denied',
        [0, 1, 1],
      ),
    ]) {
      testWidgets('$name → lưu B lần nữa thì làm lại, lần sau nữa thì không',
          (tester) async {
        arrange();
        await savePort(tester, project(nginxSubdomain: 'demo'), lpPort: '8172',
            afterSave: () async {
          expect(await drainMessages(tester), [message, 'Saved']);
          expect(commands, hasLength(reloads[0]));
          expect(io.nginxConf, reloads[0] == 0 ? isNull : contains('8169'));

          io.nginxWriteError = io.confWriteError = null;
          runReload = () async =>
              const CommandResult(exitCode: 0, stdout: '', stderr: '');
          await editAndSave(tester, '8169', '8172');
          expect(await drainMessages(tester), ['Saved']);
          expect(commands, hasLength(reloads[1]));
          expect(io.conf, newConf);
          expect(io.nginxConf, allOf(contains('8169'), contains('8172')));

          await editAndSave(tester, '8169', '8172');
          expect(await drainMessages(tester), ['Saved']);
          expect(commands, hasLength(reloads[2]));
        });
      });

      testWidgets('$name → quay về A thì áp dụng lại A', (tester) async {
        arrange();
        await savePort(tester, project(nginxSubdomain: 'demo'), lpPort: '8172',
            afterSave: () async {
          await drainMessages(tester);
          io.nginxWriteError = io.confWriteError = null;
          runReload = () async =>
              const CommandResult(exitCode: 0, stdout: '', stderr: '');
          await editAndSave(tester, '8069', '8072');
          expect(await drainMessages(tester), ['Saved']);
        });

        expect(commands, hasLength(reloads[1]));
        expect(io.conf, conf);
        expect(
            io.nginxConf,
            allOf(contains('8069'), contains('8072'), isNot(contains('8169')),
                isNot(contains('8172'))));
        expect(updates.last.httpPort, 8069);
        expect(updates.last.longpollingPort, 8072);
      });
    }

    // Chỉ port còn dang dở mới được cảnh báo lại.
    for (final (name, http, lp, before, missingKey) in [
      ('HTTP', '8169', '8072', 'longpolling_port = 8072\n', 'http_port'),
      (
        'longpolling',
        '8069',
        '8172',
        'http_port = 8069\n',
        'longpolling_port / gevent_port',
      ),
    ]) {
      testWidgets('port $name thiếu dòng → báo lại tới khi conf có dòng đó',
          (tester) async {
        final message = 'Port not updated: odoo.conf has no line for $missingKey';
        io.conf = before;
        await savePort(tester, project(), httpPort: http, lpPort: lp,
            afterSave: () async {
          expect(await drainMessages(tester), [message, 'Saved']);
          await editAndSave(tester, http, lp);
          expect(await drainMessages(tester), [message, 'Saved']);

          io.conf = conf;
          await editAndSave(tester, http, lp);
          expect(await drainMessages(tester), ['Saved']);
          expect(io.conf, 'http_port = $http\nlongpolling_port = $lp\n');
        });
      });

      testWidgets('chỉ port $name dang dở vì nginx → không báo dòng thiếu của '
          'port kia', (tester) async {
        // conf chỉ có dòng của port đang đổi.
        io.conf = name == 'HTTP' ? 'http_port = 8069\n' : 'gevent_port = 8072\n';
        runReload = () async => reloadFailed;
        await savePort(tester, project(nginxSubdomain: 'demo'),
            httpPort: http, lpPort: lp, afterSave: () async {
          expect(await drainMessages(tester), [reloadWarning, 'Saved']);
          await editAndSave(tester, http, lp);
          expect(await drainMessages(tester), [reloadWarning, 'Saved']);
        });
      });
    }

    for (final unmount in [false, true]) {
      testWidgets(
          'lưu project đang chạy thì ${unmount ? 'màn hình bị gỡ' : 'đổi DB'} '
          'rồi mới lỗi → ${unmount ? 'không crash' : 'lưu lại vẫn giữ DB'}',
          (tester) async {
        Completer<void>? gate;
        await savePort(tester, project(), httpPort: '8069',
            onUpdate: () async {
          if (gate case final failing?) {
            // Ném ở đây: lỗi của một future không đi qua zone khác.
            await failing.future;
            throw Exception('đĩa đầy');
          }
        }, afterSave: () async {
          await drainMessages(tester);
          final failing = gate = Completer<void>();
          final uncaught = <Object>[];
          await editAndSave(tester, '8169', '8172', press: (button) async {
            final onPressed = tester.widget<FilledButton>(button).onPressed!;
            runZonedGuarded(onPressed, (e, _) => uncaught.add(e));
          });
          expect(updates, hasLength(2));
          gate = null;
          if (unmount) {
            showScreen.value = false;
          } else {
            // Gọi thẳng callback: đường qua UI phải hỏi Postgres thật.
            tester
                .widget<ProjectInfoDialog>(find.byType(ProjectInfoDialog))
                .onDbChanged('demo_db');
          }
          await tester.pumpAndSettle();
          failing.complete();
          await tester.pumpAndSettle();
          expect(uncaught.map((e) => '$e'), ['Exception: đĩa đầy']);
          expect(await drainMessages(tester),
              unmount ? isEmpty : ['Exception: đĩa đầy']);
          expect(io.conf, conf);
          if (unmount) return;

          await tester.tap(find.widgetWithText(FilledButton, 'Save'));
          await tester.pumpAndSettle();
          expect(updates.last.dbName, 'demo_db');
        });
        expect(tester.takeException(), isNull);
      });
    }

    // Cửa sổ khác đã xóa project, hoặc thư mục mới đã có trong danh sách.
    for (final (result, message) in [
      (
        PatchResult.missing,
        'This item is no longer in the list, so the change was not saved. '
            'Another window may have removed it.',
      ),
      (
        PatchResult.conflict,
        'This folder is already in the list, so nothing was changed.',
      ),
    ]) {
      testWidgets('không lưu được vì ${result.name} → báo đỏ, không đụng '
          'odoo.conf và nginx, không báo "Saved"', (tester) async {
        // Lần lưu đầu không đổi gì, chỉ để mở dialog.
        await savePort(tester, project(nginxSubdomain: 'demo'),
            httpPort: '8069', afterSave: () async {
          await drainMessages(tester);
          saveResult = result;
          final uncaught = <Object>[];
          await editAndSave(tester, '8169', '8172', press: (button) async {
            final onPressed = tester.widget<FilledButton>(button).onPressed!;
            runZonedGuarded(onPressed, (e, _) => uncaught.add(e));
          });
          expect(uncaught.map((e) => '$e'), [message]);
          expect(await drainMessages(tester), [message]);
        });

        expect(io.conf, conf);
        expect(io.nginxConf, isNull);
        expect(commands, isEmpty);
      });
    }

    testWidgets('chọn DB cho project mà cửa sổ khác đã xóa → báo đỏ',
        (tester) async {
      await savePort(tester, project(), httpPort: '8069', afterSave: () async {
        await drainMessages(tester);
        saveResult = PatchResult.missing;
        // Gọi thẳng callback: đường qua UI phải hỏi Postgres thật.
        tester
            .widget<ProjectInfoDialog>(find.byType(ProjectInfoDialog))
            .onDbChanged('demo_db');
        await tester.pumpAndSettle();
        expect(await drainMessages(tester),
            [startsWith('This item is no longer in the list')]);
      });
    });

    testWidgets('lưu project lỗi một lần → báo đỏ, lưu lại thì áp dụng đủ',
        (tester) async {
      var fail = false;
      // Lần lưu đầu không đổi gì, chỉ để mở dialog.
      final logs = await savePort(tester, project(nginxSubdomain: 'demo'),
          httpPort: '8069', onUpdate: () {
        if (fail) throw Exception('đĩa đầy');
      }, afterSave: () async {
        await drainMessages(tester);
        fail = true;
        // Lỗi được ném tiếp để dialog không báo "Saved"; nó thoát ra khỏi
        // callback của nút, nên bắt bằng zone riêng để test không đỏ.
        final uncaught = <Object>[];
        await editAndSave(tester, '8169', '8172', press: (button) async {
          final onPressed = tester.widget<FilledButton>(button).onPressed!;
          runZonedGuarded(onPressed, (e, _) => uncaught.add(e));
        });
        expect(uncaught.map((e) => '$e'), ['Exception: đĩa đầy']);
        expect(await drainMessages(tester), ['Exception: đĩa đầy']);
        expect(io.conf, conf);
        expect(commands, isEmpty);

        fail = false;
        await tester.tap(find.widgetWithText(FilledButton, 'Save'));
        await tester.pumpAndSettle();
        expect(await drainMessages(tester), ['Saved']);
      });

      expect(logs, contains(allOf(contains(_projectPath), contains('đĩa đầy'))));
      expect(io.conf, newConf);
      expect(io.nginxConf, allOf(contains('8169'), contains('8172')));
      expect(commands, hasLength(1));
      expect(updates, hasLength(3));
    });

    for (final (http, lp) in [('8169', '8072'), ('8069', '8172')]) {
      testWidgets(
          'đổi DB trong lúc lưu project ($http, $lp) lỗi → lưu lại thì áp dụng',
          (tester) async {
        Completer<void>? gate;
        // Lần lưu đầu không đổi gì, chỉ để mở dialog.
        await savePort(tester, project(nginxSubdomain: 'demo'),
            httpPort: '8069', onUpdate: () async {
          final waiting = gate;
          if (waiting == null) return;
          gate = null;
          await waiting.future;
          throw Exception('đĩa đầy');
        }, afterSave: () async {
          await drainMessages(tester);
          final failing = gate = Completer<void>();
          final uncaught = <Object>[];
          await editAndSave(tester, http, lp, press: (button) async {
            final onPressed = tester.widget<FilledButton>(button).onPressed!;
            runZonedGuarded(onPressed, (e, _) => uncaught.add(e));
          });
          // Gọi thẳng callback: đường qua UI phải hỏi Postgres thật.
          tester
              .widget<ProjectInfoDialog>(find.byType(ProjectInfoDialog))
              .onDbChanged('demo_db');
          await tester.pumpAndSettle();
          failing.complete();
          await tester.pumpAndSettle();
          expect(uncaught.map((e) => '$e'), ['Exception: đĩa đầy']);
          expect(await drainMessages(tester), ['Exception: đĩa đầy']);
          expect(io.conf, conf);
          expect(commands, isEmpty);

          await tester.tap(find.widgetWithText(FilledButton, 'Save'));
          await tester.pumpAndSettle();
          expect(await drainMessages(tester), ['Saved']);
        });

        expect(io.conf, 'http_port = $http\nlongpolling_port = $lp\n');
        expect(io.nginxConf, allOf(contains(http), contains(lp)));
        expect(commands, hasLength(1));
        final saved = updates.last;
        expect(('${saved.httpPort}', '${saved.longpollingPort}', saved.dbName),
            (http, lp, 'demo_db'));
      });
    }

    String fixedBy(int port) => 'The server will still use port $port: '
        'it is set in .vscode/launch.json';
    for (final (name, args, http, lp, messages) in [
      (
        '--gevent-port khác port mới',
        ['--gevent-port=9072'],
        '8069',
        '8172',
        [fixedBy(9072)],
      ),
      (
        '--longpolling-port khác port mới',
        ['--longpolling-port', '9072'],
        '8169',
        '8172',
        [fixedBy(9072)],
      ),
      ('--gevent-port trùng port mới', ['--gevent-port=8172'], '8169', '8172', <String>[]),
      (
        '--gevent-port nhưng chỉ đổi HTTP port',
        ['--gevent-port=9072'],
        '8169',
        '8072',
        // Port 8072 của project không được dùng, dù lần lưu này không đổi nó.
        [fixedBy(9072)],
      ),
      (
        'cả hai port',
        ['--http-port=9000', '--gevent-port=9072'],
        '8169',
        '8172',
        [fixedBy(9000), fixedBy(9072)],
      ),
      (
        'conf ngoài project',
        ['-c', _sharedConfPath],
        '8169',
        '8172',
        [
          'Port not updated: the server uses a conf outside the project folder, '
              'edit it by hand: $_sharedConfPath'
        ],
      ),
    ]) {
      testWidgets('launch.json có $name → ${messages.length} cảnh báo, lưu lại '
          'vẫn vậy', (tester) async {
        io.launchArgs = args;
        await savePort(tester, project(), httpPort: http, lpPort: lp,
            afterSave: () async {
          expect(await drainMessages(tester), [...messages, 'Saved']);
          await editAndSave(tester, http, lp);
          expect(await drainMessages(tester), [...messages, 'Saved']);
        });

        expect(
            io.conf,
            args.contains(_sharedConfPath)
                ? conf
                : 'http_port = $http\nlongpolling_port = $lp\n');
      });
    }

    testWidgets('launch.json chỉ định conf không tồn tại → báo đỏ',
        (tester) async {
      io.launchArgs = ['-c', r'${workspaceFolder}/missing.conf'];
      await savePort(tester, project(), afterSave: () async {
        expect(await drainMessages(tester), [
          allOf(startsWith('Failed to update odoo.conf: '),
              contains('No such file or directory')),
          'Saved',
        ]);
      });
      expect(io.conf, conf);
    });
  });

  group('nginx hợp lệ', () {
    const warning = 'Nginx config changed but not fully applied: '
        'nginx reload: container is not running';
    const reloadFailed = CommandResult(
        exitCode: 1, stdout: '', stderr: 'container is not running');

    setUp(() => io.domainSuffix = '.x.test');

    testWidgets('reload lỗi → SnackBar đỏ, conf và port vẫn được ghi',
        (tester) async {
      runReload = () async => reloadFailed;

      await savePort(tester, project(nginxSubdomain: 'demo'));

      expect(commands, [
        ['exec', 'khong-ton-tai-nginx-test', 'nginx', '-s', 'reload'],
      ]);
      expect(io.nginxConf, contains('8169'));
      expect(updates.single.httpPort, 8169);
      expect(updates.single.nginxSubdomain, 'demo');
      expect(find.text(warning), findsOneWidget);
      expect(tester.widget<SnackBar>(find.byType(SnackBar)).backgroundColor,
          Colors.red);
      await nextSnackBar(tester);
      expect(find.text('Saved'), findsOneWidget);
    });

    testWidgets('reload được → chỉ hiện "Saved"', (tester) async {
      await savePort(tester, project(nginxSubdomain: 'demo'));

      expect(commands, hasLength(1));
      expect(io.nginxConf, contains('8169'));
      expect(find.text('Saved'), findsOneWidget);
    });

    // HTTP port mới đã vào odoo.conf nên nginx phải theo nó.
    testWidgets('odoo.conf thiếu dòng và reload lỗi → lần lượt báo cả hai',
        (tester) async {
      io.conf = '[options]\nhttp_port = 8069\n';
      io.nginxConf = oldNginxConf;
      runReload = () async => reloadFailed;

      await savePort(tester, project(nginxSubdomain: 'demo'), lpPort: '8172');

      expect(
          find.text('Port not updated: odoo.conf has no line for '
              'longpolling_port / gevent_port'),
          findsOneWidget);
      expect(io.nginxConf, contains('8169'));
      await nextSnackBar(tester);
      expect(find.text(warning), findsOneWidget);
      await nextSnackBar(tester);
      expect(find.text('Saved'), findsOneWidget);
    });

    for (final conf in ['[options]\n', 'longpolling_port = 8072\n']) {
      testWidgets(
          'port đang đổi không có dòng trong ${jsonEncode(conf)} → chỉ báo điều '
          'đó, không đụng nginx', (tester) async {
        io.conf = conf;
        io.nginxConf = oldNginxConf;
        runReload = () async => reloadFailed;

        final logs = await savePort(tester, project(nginxSubdomain: 'demo'));

        expect(
            find.text('Port not updated: odoo.conf has no line for http_port'),
            findsOneWidget);
        expect(logs.where((l) => l.contains('nginx')), isEmpty);
        expect(io.nginxConf, oldNginxConf);
        expect(commands, isEmpty);
        await nextSnackBar(tester);
        expect(find.text('Saved'), findsOneWidget);
      });
    }

    testWidgets('màn hình đã unmount khi reload lỗi → không crash',
        (tester) async {
      final gate = Completer<CommandResult>();
      runReload = () => gate.future;

      final logs = await savePort(tester, project(nginxSubdomain: 'demo'),
          afterSave: () async {
        expect(commands, hasLength(1));
        showScreen.value = false;
        await tester.pumpAndSettle();
        gate.complete(reloadFailed);
        await tester.pumpAndSettle();
      });

      expect(tester.takeException(), isNull);
      expect(logs, contains(contains('container is not running')));
      expect(logs, isNot(contains(contains('nginx conf update failed'))));
      expect(find.text(warning), findsNothing);
    });
  });
}
