// Hai câu hỏi mà bản cập nhật dựa vào: còn những cửa sổ nào đang mở, và app có thật sự
// chạy từ một AppImage không. Regression test cho bug D5 và D7, và cho lỗi của lần sửa
// đầu: file đăng ký của một cửa sổ đã chết trỏ tới một chương trình khác.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/services/instance_service.dart';
import 'package:path/path.dart' as p;

import 'support/folders.dart';
import 'support/home_io.dart';
import 'support/update_home.dart';

void main() {
  group('livePids', () {
    late HomeIO io;
    late String programs;

    setUp(() {
      final temp = tempFolder('instances_');
      programs = p.join(temp, 'programs');
      io = HomeIO(temp)..checkRedirected();
      IOOverrides.global = io;
      addTearDown(() => IOOverrides.global = null);
    });

    test('has the windows of this app only, and forgets the others', () async {
      final own = p.basename(Platform.resolvedExecutable);
      final windows = {
        pid,
        (await startProgram(programs, own)).pid,
        // Windows và macOS mở được app bằng tên viết hoa khác đi.
        (await startProgram(p.join(programs, 'upper'), own.toUpperCase())).pid,
      };
      final unregistered = (await startProgram(programs, own)).pid;
      final other = (await startProgram(programs, 'other')).pid;
      final longer = (await startProgram(programs, '$own-2')).pid;
      final closed = await Process.start('true', []);
      await closed.exitCode;
      final kept = {
        for (final id in windows) '$id.json': '{"pid": $id}',
        '$unregistered.show': 'show',
        '${closed.pid}.json.bak': '{}',
        '${closed.pid}': '',
        '.tray.lock': '${closed.pid}',
        'notes.json': '{"pid": ${closed.pid}}',
      };
      fill(io.instancesDir, {
        ...kept,
        for (final id in [closed.pid, other, longer])
          '$id.json': '{"pid": $id}',
      });

      expect(await InstanceService.livePids(), windows);
      expect(snapshot(io.instancesDir), kept);
    }, skip: Platform.isWindows); // ở đó chương trình giả cần một file .exe

    test('is empty when no window was ever registered', () async {
      expect(await InstanceService.livePids(), isEmpty);
    });
  });

  // `flutter_tester` không phải AppImage và có tên ngắn, nên hỏi một chương trình khác.
  group('a compiled program', () {
    // Dài hơn 15 ký tự, như tên của app: Linux chỉ giữ chừng đó.
    const name = 'WorkspaceConfiguration';
    late Directory mount;
    late Directory elsewhere;
    late String program;
    late String home;

    setUpAll(() async {
      mount = Directory('/tmp').createTempSync('.mount_oac_test');
      elsewhere = Directory('/tmp').createTempSync('oac_no_mount_');
      home = p.join(elsewhere.path, 'home');
      Directory(home).createSync();
      program = p.join(mount.path, name);
      final compiled = await Process.run(
        p.join(Platform.environment['FLUTTER_ROOT']!, 'bin', 'cache',
            'dart-sdk', 'bin', 'dart'),
        ['compile', 'exe', '-o', program, 'test/support/app_image_main.dart'],
        environment: {'HOME': home},
      );
      expect(compiled.exitCode, 0,
          reason: '${compiled.stdout}${compiled.stderr}');
    });

    tearDownAll(() {
      mount.deleteSync(recursive: true);
      elsewhere.deleteSync(recursive: true);
    });

    Future<List<String>> ask(String program, String? appImage) async {
      final result = await Process.run(
        program,
        [],
        environment: {
          'APPIMAGE': ?appImage,
          'HOME': home,
          'PATH': Platform.environment['PATH']!,
        },
        includeParentEnvironment: false,
      );
      expect(result.exitCode, 0, reason: '${result.stderr}');
      return (result.stdout as String).split('\n');
    }

    // Một AppImage chạy từ `/tmp/.mount_…`, và chỉ chương trình nằm ở đó mới là nó.
    test('is an AppImage only inside the mount', () async {
      final copy = File(program).copySync(p.join(elsewhere.path, 'app')).path;

      expect((await ask(program, '/apps/Mine.AppImage')).first,
          '/apps/Mine.AppImage');
      expect((await ask(program, '')).first, 'null');
      expect((await ask(program, null)).first, 'null');
      // Được mở từ một AppImage khác, ví dụ một terminal.
      expect((await ask(copy, '/apps/Other.AppImage')).first, 'null');
    });

    test('finds its windows by a name that Linux cuts off', () async {
      final window = await startProgram(p.join(elsewhere.path, 'bin'), name);
      final other = await startProgram(p.join(elsewhere.path, 'bin'), 'Workspace');
      final instances =
          p.join(home, '.config', 'odoo_auto_config', 'instances');
      fill(instances, {
        '${window.pid}.json': '{}',
        '${other.pid}.json': '{}',
      });

      expect((await ask(program, null))[1], '${window.pid}');
      expect(snapshot(instances).keys, ['${window.pid}.json']);
    });
  }, skip: !Platform.isLinux); // chỉ Linux có AppImage và cắt tên
}
