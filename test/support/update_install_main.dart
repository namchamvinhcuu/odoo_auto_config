// Phần chạy trong tiến trình riêng của `update_service_test.dart`. HOME là thư mục tạm,
// `xdg-open` là bản giả trong PATH, và `APPIMAGE` là của một app khác.
//
// Các script ở hai test cuối chờ tiến trình này kết thúc, nên kết quả của chúng được
// kiểm tra ở `update_service_test.dart`.

import 'dart:ffi';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/services/app_shutdown.dart';
import 'package:odoo_auto_config/services/instance_service.dart';
import 'package:odoo_auto_config/services/update_installer.dart';
import 'package:odoo_auto_config/services/update_service.dart';
import 'package:path/path.dart' as p;

import 'fake_gh.dart';
import 'fake_odoo.dart';
import 'fake_releases.dart';
import 'folders.dart';
import 'update_home.dart';

const _heldFile = 200;

void main() {
  requireFakeGh();

  final configDir =
      p.join(Platform.environment['HOME']!, '.config', 'odoo_auto_config');
  final instances = p.join(configDir, 'instances');
  final quitSignal = File(p.join(instances, '.quit_all'));
  late FakeReleases releases;
  late List<int> exits;

  setUp(() async {
    releases = await FakeReleases.start();
    exits = [];
    AppShutdown.reset();
    AppShutdown.exitApp = exits.add;
    addTearDown(() => UpdateService.installedAppForTest = null);
  });

  /// Nơi trình duyệt giả ghi các địa chỉ nó được mở.
  File fakeBrowser() {
    final opened = File(p.join(fakeGhRoot, 'browser.log'));
    if (opened.existsSync()) opened.deleteSync();
    writeScript(p.join(fakeGhRoot, 'bin', 'xdg-open'),
        'echo "\$*" >> "${opened.path}"');
    return opened;
  }

  // Regression test cho bug D5 và D15: app cài từ .deb, được mở từ một AppImage khác.
  testWidgets('an app that cannot replace itself opens the release page',
      (tester) async {
    final opened = fakeBrowser();
    expect(Platform.environment['APPIMAGE'], isNotEmpty);
    expect(UpdateService.installedApp, isNull);
    await openHome(tester);
    await settle(tester, 'banner', () => shows(l10n.updateOpenReleasePage));
    expect(shows(l10n.updateNow), isFalse);

    await tester.tap(find.text(l10n.updateOpenReleasePage));
    await settle(tester, 'trình duyệt', opened.existsSync);
    await tester.pump(const Duration(seconds: 1));

    expect(opened.readAsLinesSync(), [FakeReleases.page]);
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.byType(SnackBar), findsNothing);
    expect(releases.downloads, 0);
    expect(quitSignal.existsSync(), isFalse);
    expect(exits, isEmpty);
  });

  // Có lỗi lặp lại mãi, như thư mục không ghi được: người dùng cần một lối khác.
  for (final readOnly in [false, true]) {
    testWidgets(
        'after a failed ${readOnly ? 'installation' : 'download'} the release '
        'page is one click away', (tester) async {
      final opened = fakeBrowser();
      final folder = p.join(fakeGhRoot, 'failed-$readOnly');
      UpdateService.installedAppForTest =
          writeScript(p.join(folder, 'App'), 'exit 0');
      if (readOnly) lockFolder(folder);
      await openHome(tester);
      await settle(tester, 'banner', () => shows(l10n.updateNow));
      await tester.tap(find.text(l10n.updateNow));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(find.widgetWithText(FilledButton, l10n.updateNow));
      final action =
          find.widgetWithText(SnackBarAction, l10n.updateOpenReleasePage);
      await settle(tester, 'lỗi', () => action.evaluate().isNotEmpty);
      expect(
          shows(readOnly ? l10n.updateInstallFailed : l10n.updateDownloadFailed),
          isTrue);
      expect(opened.existsSync(), isFalse);

      await tester.pump(const Duration(seconds: 1));
      await tester.tap(action);
      await settle(tester, 'trình duyệt', opened.existsSync);

      expect(opened.readAsLinesSync(), [FakeReleases.page]);
      expect(exits, isEmpty);
    });
  }

  /// Lần cài hỏng với [error] sau khi tải xong: app còn nguyên, và không cửa sổ nào
  /// đóng. [broken] là lệnh hệ thống bị hỏng.
  Future<void> expectNothingCloses(Matcher error, {String? broken}) async {
    await InstanceService.register();
    final folder = p.join(fakeGhRoot, 'untouched');
    UpdateService.installedAppForTest =
        writeScript(p.join(folder, 'App'), 'exit 0');
    final before = snapshot(folder);
    // Sau cùng: `writeScript` cũng cần `chmod` thật.
    if (broken != null) {
      final fake = writeScript(p.join(fakeGhRoot, 'bin', broken),
          'echo "$broken is broken" >&2; exit 1');
      addTearDown(() => File(fake).deleteSync());
    }

    await expectLater(
        UpdateService.install(await UpdateService.checkForUpdate()),
        throwsA(error));

    expect(releases.downloads, 1);
    expect(snapshot(folder), before);
    expect(File(p.join(instances, '$pid.json')).existsSync(), isTrue);
    expect(quitSignal.existsSync(), isFalse);
    expect(exits, isEmpty);
  }

  // `ps`: không biết cửa sổ nào đang mở thì không được thay app. `chmod` chạy sau đó,
  // ngay trước script: chưa có script thì chưa được đóng gì.
  for (final broken in ['ps', 'chmod']) {
    test('nothing closes when $broken fails', () async {
      releases.app = 'new';
      await expectNothingCloses(
          isA<ProcessException>()
              .having((e) => '$e', 'text', contains('$broken is broken')),
          broken: broken);
    });
  }

  // Regression test: trang của một proxy (HTTP 200) đã thay app. Ở đây vì không có lần
  // kiểm tra kích thước thì script sẽ chạy, và nó ghi log vào HOME.
  test('nothing closes after a complete download of another size', () async {
    releases
      ..app = '<html>Blocked by the proxy</html>'
      ..size = 90000000;
    await expectNothingCloses(isA<UpdateDownloadException>()
        .having((e) => '$e', 'text', '33 bytes, not 90000000'));
  });

  // Trên Windows lệnh này đi qua `cmd.exe`, ở đây qua `sh`: cả hai đọc `&` trong một
  // tham số như code.
  for (final (what, target, script) in [
    (
      'portable',
      r'''/apps/it's "my" & $HOME [1]/App.exe''',
      UpdateInstaller.portableScript
    ),
    ('MSIX', '', UpdateInstaller.msixScript),
  ]) {
    test('Windows, $what: every path goes through the environment', () async {
      final seen = p.join(fakeGhRoot, 'powershell-$what');
      writeScript(p.join(fakeGhRoot, 'bin', 'powershell.exe'), '''
for value in "\$PWD" "\$*" "\$WSC_NEW" "\${WSC_TARGET-unset}" "\$WSC_STAGING" "\$WSC_LOG" "\$WSC_LIMIT" "\$WSC_PIDS"; do
  printf '%s\\n' "\$value"
done > "$seen.tmp"
mv "$seen.tmp" "$seen"''');

      await UpdateInstaller.startWindows(
        newApp: r'/apps/a & b $x/new.exe',
        target: target,
        staging: r'/apps/a & b $x',
        pids: [12, 345],
      );
      await waitFor('powershell', File(seen).existsSync);

      final [folder, args, ...values] = File(seen).readAsLinesSync();
      // Trước khi xóa: nếu app quên đổi thư mục thì đây là thư mục của project.
      expect(p.basename(folder), startsWith('wsc-update-script-'));
      expect(p.dirname(folder), Directory.systemTemp.resolveSymbolicLinksSync());
      addTearDown(() => Directory(folder).deleteSync(recursive: true));
      expect(args,
          '-WindowStyle Hidden -ExecutionPolicy Bypass -File update.ps1');
      expect(values, [
        r'/apps/a & b $x/new.exe',
        target,
        r'/apps/a & b $x',
        p.join(configDir, 'update.log'),
        '20',
        '12 345',
      ]);
      expect(snapshot(folder), {'update.ps1': script});
    });
  }

  /// App cũ `[name]/App`, và một bản mới ghi tên nó vào `[name].started`, kèm các cửa sổ
  /// trong [windows] còn mở và việc nó có giữ file [_heldFile] của app cũ hay không.
  String prepare(String name, List<int> windows) {
    final started = p.join(fakeGhRoot, '$name.started');
    releases.app = '''
#!/bin/sh
for id in ${windows.join(' ')}; do kill -0 \$id 2>/dev/null && echo "\$id runs"; done > "$started.tmp"
[ ! -L /proc/\$\$/fd/$_heldFile ] || echo "holds a file" >> "$started.tmp"
echo new >> "$started.tmp"
mv "$started.tmp" "$started"
''';
    return writeScript(
        p.join(fakeGhRoot, name, 'App'), 'echo old >> "$started"');
  }

  test('closes every window once, and a script waits for them', () async {
    // Đóng khi thấy tín hiệu, nhưng cần một lúc, như một cửa sổ đang dừng server.
    final other = await startProgram(
      p.join(fakeGhRoot, 'window'),
      p.basename(Platform.resolvedExecutable),
      r'while [ ! -e "$0" ]; do sleep 0.1; done; sleep 1',
      [quitSignal.path],
    );
    final closed = await Process.start('true', []);
    await closed.exitCode;
    await InstanceService.register();
    fill(instances, {
      '${other.pid}.json': '{"pid": ${other.pid}}',
      '${closed.pid}.json': '{"pid": ${closed.pid}}',
    });
    final app = prepare('one', [pid, other.pid]);
    final link = Link(p.join(fakeGhRoot, 'link'))..createSync(app);
    UpdateService.installedAppForTest = link.path;
    // Một file mà phần native của app đang mở, như AppImage. File do Dart mở thì không
    // bao giờ sang tiến trình khác, nên không thử được bằng nó.
    final libc = DynamicLibrary.process();
    libc.lookupFunction<Int Function(Int, Int), int Function(int, int)>('dup2')(
        0, _heldFile);
    addTearDown(() => libc.lookupFunction<Int Function(Int), int Function(int)>(
        'close')(_heldFile));
    expect(Link('/proc/self/fd/$_heldFile').existsSync(), isTrue);
    // Thoát trước khi mở script thì app đóng mà không có gì mở nó lại.
    bool? scriptRan;
    AppShutdown.exitApp = (code) {
      exits.add(code);
      final script = Process.runSync('ps', ['-axww', '-o', 'args=']).stdout;
      scriptRan = '$script'.contains('wsc_update ${p.dirname(app)}/');
    };

    await UpdateService.install(await UpdateService.checkForUpdate());

    expect(scriptRan, isTrue);
    expect(exits, [0]);
    expect(quitSignal.existsSync(), isTrue);
    final log = File(p.join(configDir, 'update.log'));
    await waitFor('script chạy',
        () => log.existsSync() && log.readAsStringSync().contains('\n'));
    final waiting = log.readAsLinesSync().first;
    expect(waiting, startsWith('Waiting for: '));
    expect(waiting.split(': ').last.split(' ').toSet(),
        {'$pid', '${other.pid}'});
    // Cửa sổ này còn mở, nên app cũ còn ở đó.
    await other.exitCode;
    await Future<void>.delayed(const Duration(milliseconds: 600));
    expect(File(app).readAsStringSync(), contains('echo old'));
  });

  test('closes this window also when the others cannot be told', () async {
    // Không có thư mục này thì `.quit_all` không ghi được.
    Directory(instances).deleteSync(recursive: true);
    UpdateService.installedAppForTest = prepare('two', [pid]);

    await UpdateService.install(await UpdateService.checkForUpdate());

    expect(exits, [0]);
    expect(quitSignal.existsSync(), isFalse);
  });
}
