// Regression test cho khóa của `StorageService`:
// - `.lock` không mở được thì mọi lần lưu sau đó bị treo;
// - tiến trình khác đang giữ khóa thì lần lưu lỗi ngay thay vì chờ;
// - khóa được nhả sau khi lần lưu kế tiếp đã bắt đầu.
//
// Chạy trên file thật trong thư mục tạm, xem `support/redirect_config_io.dart`.

@Timeout(Duration(seconds: 20))
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/services/storage_service.dart';
import 'package:path/path.dart' as p;

import 'support/redirect_config_io.dart';

/// Giữ khóa, chờ một dòng ở stdin, ghi config như một cửa sổ khác của app rồi
/// mới nhả khóa.
const _holderScript = '''
import 'dart:io';

Future<void> main(List<String> args) async {
  final [lockPath, configPath, content] = args;
  final lock = await File(lockPath).open(mode: FileMode.write);
  await lock.lock(FileLock.exclusive);
  stdout.writeln('locked');
  await stdin.first;
  await File(configPath).writeAsString(content);
  await lock.close();
  exit(0);
}
''';

/// `dart` của chính Flutter SDK đang chạy test
/// (`<sdk>/bin/cache/artifacts/engine/<platform>/flutter_tester`).
String get _dart => p.join(
      p.dirname(p.dirname(p.dirname(p.dirname(Platform.resolvedExecutable)))),
      'dart-sdk',
      'bin',
      Platform.isWindows ? 'dart.exe' : 'dart',
    );

class _ObservedLockFile extends Fake implements File {
  _ObservedLockFile(this._real, this.events);

  final File _real;
  final List<String> events;

  @override
  Directory get parent => _real.parent;

  @override
  Future<RandomAccessFile> open({FileMode mode = FileMode.read}) async {
    events.add('open');
    return _ObservedLock(await _real.open(mode: mode), events);
  }
}

class _ObservedLock extends Fake implements RandomAccessFile {
  _ObservedLock(this._real, this.events);

  final RandomAccessFile _real;
  final List<String> events;

  @override
  Future<RandomAccessFile> lock(
      [FileLock mode = FileLock.exclusive, int start = 0, int end = -1]) async {
    await _real.lock(mode, start, end);
    events.add('locked');
    return this;
  }

  @override
  Future<RandomAccessFile> unlock([int start = 0, int end = -1]) async {
    await _real.unlock(start, end);
    return this;
  }

  @override
  Future<void> close() async {
    // Đủ lâu để lần lưu kế tiếp lộ ra nếu nó không chờ.
    await Future<void>.delayed(const Duration(milliseconds: 50));
    await _real.close();
    events.add('closed');
  }
}

void main() {
  const one = {'path': '/p/one'};
  const two = {'path': '/p/two'};

  late Directory temp;
  late File config;
  late String lockPath;
  late RedirectConfigIO io;

  Future<T> isolated<T>(Future<T> Function() body) =>
      IOOverrides.runWithIOOverrides(body, io);

  Future<Object?> savedProjects() async =>
      (jsonDecode(await config.readAsString()) as Map)['projects'];

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('oac_config_lock_');
    addTearDown(() => temp.delete(recursive: true));
    config = File(p.join(temp.path, configFileName));
    lockPath = p.join(temp.path, lockFileName);
    io = RedirectConfigIO(temp.path)..checkRedirected();
  });

  test('queued saves: the lock is released before the next one starts',
      () async {
    final events = <String>[];
    io.wrapLock = (real) => _ObservedLockFile(real, events);

    await isolated(() => Future.wait([
          StorageService.addProject(one),
          StorageService.addProject(two),
        ]));

    expect(events, ['open', 'locked', 'closed', 'open', 'locked', 'closed']);
    expect(await savedProjects(), [one, two]);
  });

  // `.lock` có thể đang bị cửa sổ khác giữ, nên mở nó không được xóa nội dung.
  test('a save does not truncate the lock file', () async {
    final lock = File(lockPath);
    await lock.writeAsString('held');

    await isolated(() => StorageService.addProject(one));

    expect(await lock.readAsString(), 'held');
    expect(await savedProjects(), [one]);
  });

  test('a save waits for another process and keeps what that one wrote',
      () async {
    final script = File(p.join(temp.path, 'holder.dart'));
    await script.writeAsString(_holderScript);
    final holder = await Process.start(_dart, [
      script.path,
      lockPath,
      config.path,
      jsonEncode({
        'projects': [one],
      }),
    ]);
    addTearDown(holder.kill);
    final errors = holder.stderr.transform(utf8.decoder).join();
    expect(await holder.stdout.transform(utf8.decoder).first,
        contains('locked'));

    var finished = false;
    final save = isolated(() => StorageService.addProject(two))
        .whenComplete(() => finished = true);
    await Future<void>.delayed(const Duration(milliseconds: 400));
    expect(finished, isFalse);
    expect(await config.exists(), isFalse);

    holder.stdin.writeln();
    await save;

    expect(await holder.exitCode, 0, reason: await errors);
    expect(await savedProjects(), [one, two]);
  });

  test('a lock file that cannot be opened fails that save only', () async {
    // Thư mục trùng tên làm `open` lỗi.
    await Directory(lockPath).create();
    await expectLater(isolated(() => StorageService.addProject(one)),
        throwsA(isA<FileSystemException>()));
    expect(await config.exists(), isFalse);

    await Directory(lockPath).delete();
    await isolated(() => StorageService.addProject(two));

    expect(await savedProjects(), [two]);
  });

  test('startup step: a lock file that cannot be opened is only logged',
      () async {
    final logs = <String>[];
    final original = debugPrint;
    debugPrint = (message, {wrapWidth}) => logs.add(message ?? '');
    addTearDown(() => debugPrint = original);
    await config.writeAsString(jsonEncode({
      'settings': {'gitToken': 'fake-token'},
    }));
    await Directory(lockPath).create();

    await isolated(StorageService.secureExistingConfig);

    expect(logs, [contains('cannot secure the existing config')]);
    expect(logs.single, isNot(contains('fake-token')));
  });
}
