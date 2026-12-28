// Script thay app bằng bản mới trên macOS và Linux, chạy thật trong thư mục tạm.
// Regression test cho bug D6 và D7: cập nhật hỏng thì máy không còn app nào, và script
// chỉ chờ một cửa sổ. Mọi trường hợp phải kết thúc với đúng một app được mở.
//
// `uname` và `open` là bản giả: "app" ở đây chỉ ghi tên của nó vào file `started`.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/services/update_installer.dart';
import 'package:path/path.dart' as p;

import 'support/folders.dart';

void main() {
  late String temp;
  late String bin;
  late File started;
  late File log;

  /// Thư mục chứa app; `.new` trong đó là nơi bản mới được tải về.
  late String folder;
  late String staging;

  /// Tên app đã được mở, theo thứ tự.
  List<String> starts() =>
      started.existsSync() ? started.readAsLinesSync() : [];

  List<String> inFolder() => [
        for (final entity in Directory(folder).listSync())
          p.basename(entity.path),
      ]..sort();

  /// Một app một file, như AppImage. Nó ghi cả thư mục nó chạy trong đó.
  String appFile(String path, String name) =>
      writeScript(path, 'echo "$name in \$(pwd)" >> "${started.path}"');

  /// Một app là một thư mục, như trên macOS.
  String appFolder(String path, String name) {
    fill(path, {'Contents/version': name});
    return path;
  }

  String versionOf(String app) =>
      File(p.join(app, 'Contents', 'version')).readAsStringSync();

  void useFolder(String name) {
    folder = p.join(temp, name);
    staging = p.join(folder, '.new');
    Directory(staging).createSync(recursive: true);
  }

  setUp(() {
    final created = Directory.systemTemp.createTempSync('update_script_');
    addTearDown(() => created.deleteSync(recursive: true));
    temp = created.resolveSymbolicLinksSync();
    bin = p.join(temp, 'bin');
    started = File(p.join(temp, 'started'));
    log = File(p.join(temp, 'update.log'));
    writeScript(p.join(bin, 'uname'), 'echo Linux');
    useFolder('apps');
  });

  void useMac() {
    writeScript(p.join(bin, 'uname'), 'echo Darwin');
    writeScript(
        p.join(bin, 'open'), 'echo "open \$*" >> "${started.path}"');
  }

  Future<void> run(String newApp, String target,
      {List<int> pids = const [], int limit = 10, String? logPath}) async {
    final script = await Process.start(
      '/bin/bash',
      [
        '-c',
        UpdateInstaller.unixScript,
        'wsc_update',
        newApp,
        target,
        staging,
        logPath ?? log.path,
        '$limit',
        for (final pid in pids) '$pid',
      ],
      environment: {'PATH': '$bin:${Platform.environment['PATH']}'},
    );
    addTearDown(() => script.kill(ProcessSignal.sigkill));
    await Future.wait([script.stdout.drain<void>(), script.stderr.drain<void>()]);
    await script.exitCode.timeout(const Duration(seconds: 30));
  }

  /// Một cửa sổ đang mở: chạy cho tới khi bị đóng.
  Future<Process> window([String program = 'sleep']) async {
    final process = await Process.start(program, ['60']);
    addTearDown(() => process.kill(ProcessSignal.sigkill));
    return process;
  }

  bool alive(Process process) =>
      Process.runSync('/bin/kill', ['-0', '${process.pid}']).exitCode == 0;

  group('a file', () {
    for (final name in ['apps', r'''it's "my" $HOME & `id`; #1 *''']) {
      test('is replaced and started: $name', () async {
        useFolder(name);
        final target = appFile(p.join(folder, 'My App.AppImage'), 'old');
        final newApp = appFile(p.join(staging, 'v2.AppImage'), 'new');

        await run(newApp, target);

        expect(starts(), ['new in /']);
        expect(inFolder(), ['My App.AppImage']);
        expect(log.readAsStringSync(), contains('Updated $target\n'));
      });
    }

    test('stays and is started when the new one is missing', () async {
      final target = appFile(p.join(folder, 'App'), 'old');

      await run(p.join(staging, 'none'), target);

      expect(starts(), ['old in /']);
      expect(inFolder(), ['App']);
      expect(log.readAsStringSync(), isNot(contains('Updated')));
    });

    test('stays and is started when the folder became read-only', () async {
      final target = appFile(p.join(folder, 'App'), 'old');
      final newApp = appFile(p.join(staging, 'v2'), 'new');
      lockFolder(folder);

      await run(newApp, target);

      expect(starts(), ['old in /']);
      // Thư mục tải về, giờ rỗng, không xóa được nữa.
      expect(inFolder(), ['.new', 'App']);
    });

    test('is replaced when no log can be written', () async {
      final target = appFile(p.join(folder, 'App'), 'old');
      final newApp = appFile(p.join(staging, 'v2'), 'new');

      await run(newApp, target, logPath: p.join(temp, 'none', 'update.log'));

      expect(starts(), ['new in /']);
      expect(inFolder(), ['App']);
    });

    test('is replaced while the old program still runs', () async {
      // Giữ tên `sleep`: có máy gộp mọi lệnh vào một file và chọn lệnh theo tên.
      final target = p.join(folder, 'sleep');
      final real = Process.runSync('/bin/sh', ['-c', 'command -v sleep']);
      File((real.stdout as String).trim()).copySync(target);
      final old = await window(target);
      final newApp = appFile(p.join(staging, 'v2'), 'new');

      await run(newApp, target, pids: [old.pid], limit: 1);

      expect(starts(), ['new in /']);
      expect(inFolder(), ['sleep']);
      expect(alive(old), isTrue);
    }, skip: !Platform.isLinux); // macOS không chạy bản sao của lệnh hệ thống
  });

  group('waits', () {
    test('until every window is closed', () async {
      final target = appFile(p.join(folder, 'App'), 'old');
      final newApp = appFile(p.join(staging, 'v2'), 'new');
      final windows = [await window(), await window(), await window()];

      final done =
          run(newApp, target, pids: [for (final w in windows) w.pid], limit: 25);
      for (final w in windows) {
        await Future<void>.delayed(const Duration(milliseconds: 600));
        expect(starts(), isEmpty);
        expect(File(newApp).existsSync(), isTrue);
        w.kill();
      }
      await done;

      expect(starts(), ['new in /']);
    });

    test('no longer than the limit, for all windows together', () async {
      final target = appFile(p.join(folder, 'App'), 'old');
      final newApp = appFile(p.join(staging, 'v2'), 'new');
      final windows = [for (var i = 0; i < 4; i++) await window()];

      final elapsed = Stopwatch()..start();
      await run(newApp, target,
          pids: [for (final w in windows) w.pid], limit: 2);

      expect(elapsed.elapsed, greaterThan(const Duration(seconds: 1)));
      expect(elapsed.elapsed, lessThan(const Duration(seconds: 7)));
      expect(windows.where(alive), hasLength(4));
      expect(starts(), ['new in /']);
      expect(inFolder(), ['App']);
    });
  });

  group('a folder', () {
    late String target;

    setUp(() {
      useMac();
      target = appFolder(p.join(folder, 'My App.app'), 'old');
    });

    test('is replaced and opened', () async {
      await run(appFolder(p.join(staging, 'New.app'), 'new'), target);

      expect(starts(), ['open -n $target']);
      expect(inFolder(), ['My App.app']);
      expect(versionOf(target), 'new');
      expect(Directory(p.join(target, 'New.app')).existsSync(), isFalse);
    });

    test('comes back and is opened when the new one is missing', () async {
      await run(p.join(staging, 'New.app'), target);

      expect(starts(), ['open -n $target']);
      expect(inFolder(), ['My App.app']);
      expect(versionOf(target), 'old');
    });

    test('stays and is opened when its parent became read-only', () async {
      final newApp = appFolder(p.join(staging, 'New.app'), 'new');
      lockFolder(folder);

      await run(newApp, target);

      expect(starts(), ['open -n $target']);
      expect(versionOf(target), 'old');
    });

    test('is opened where it is when it cannot be put back', () async {
      // Chỉ lần đổi tên đầu tiên thành công.
      writeScript(p.join(bin, 'mv'), '''
[ ! -e "$temp/moved" ] || exit 1
: > "$temp/moved"
exec /bin/mv "\$@"''');

      await run(appFolder(p.join(staging, 'New.app'), 'new'), target);

      final left = p.join(folder, inFolder().single);
      // Vẫn là `.app`, để người dùng mở được bằng tay.
      expect(p.basename(left), matches(r'^My App\.old-\d+\.app$'));
      expect(starts(), ['open -n $left']);
      expect(versionOf(left), 'old');
    });
  });
}
