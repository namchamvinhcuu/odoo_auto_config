// Regression test cho bug: lần lưu ghi thẳng vào file config, nên lỗi giữa chừng
// (đĩa đầy, app bị tắt) để lại file dở dang, và lần lưu kế tiếp ghi đè một config
// gần như rỗng. Nay nội dung được ghi vào file `.tmp` rồi đổi tên.
//
// Chạy trên file thật trong thư mục tạm, xem `support/redirect_config_io.dart`.

@Timeout(Duration(seconds: 20))
library;

import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/services/storage_service.dart';
import 'package:path/path.dart' as p;

import 'support/redirect_config_io.dart';

/// Đọc quyền của một file liên tục cho tới khi file `stopPath` xuất hiện.
void _recordModes((String, String, SendPort, SendPort) args) {
  final (path, stopPath, ready, done) = args;
  final modes = <String>{};
  ready.send(null);
  while (!File(stopPath).existsSync()) {
    final stat = FileStat.statSync(path);
    if (stat.type != FileSystemEntityType.notFound) {
      modes.add((stat.mode & 0x1FF).toRadixString(8));
    }
  }
  done.send(modes);
}

void main() {
  // Định dạng khác với định dạng app ghi ra, để lộ mọi lần ghi lại.
  const before = '{"unknownKey":  42, "projects": []}\n';
  const one = {'path': '/p/one'};
  const after = {
    'unknownKey': 42,
    'projects': [one],
  };

  late Directory temp;
  late File config;
  late File tempFile;
  late RedirectConfigIO io;

  Future<T> isolated<T>(Future<T> Function() body) =>
      IOOverrides.runWithIOOverrides(body, io);

  Future<void> save() => isolated(() => StorageService.addProject(one));

  Future<String> modeOf(File file) async =>
      ((await file.stat()).mode & 0x1FF).toRadixString(8);

  Future<void> chmod(String mode, File file) async =>
      expect((await Process.run('chmod', [mode, file.path])).exitCode, 0);

  List<String> namesIn(Directory dir) =>
      [for (final entity in dir.listSync()) p.basename(entity.path)];

  setUp(() async {
    // Trên macOS thư mục tạm nằm sau một symlink; config là symlink thì
    // `StorageService` dùng path đã giải, nên ở đây cũng phải dùng path đó.
    final created = await Directory.systemTemp.createTemp('oac_atomic_write_');
    temp = Directory(await created.resolveSymbolicLinks());
    addTearDown(() => temp.delete(recursive: true));
    config = File(p.join(temp.path, configFileName));
    tempFile = File(p.join(temp.path, tempFileName));
    io = RedirectConfigIO(temp.path)..checkRedirected();
  });

  // Windows không có quyền POSIX, và tạo symlink ở đó cần quyền riêng.
  final posixGroup = Platform.isWindows ? (_, _) {} : group;

  test('the config keeps its old content until a complete file replaces it',
      () async {
    await config.writeAsString(before);
    final steps = <String>[];
    io.wrapWrites = (real) => ObservedFile(
          real,
          onWrite: (_, _) async {
            expect(await config.readAsString(), before);
            steps.add('write ${p.basename(real.path)}');
          },
          onFlush: () => steps.add('flush'),
          onRename: (file) async {
            expect(await config.readAsString(), before);
            expect(jsonDecode(await file.readAsString()), after);
            steps.add('rename');
          },
        );

    await save();

    expect(steps, ['write $tempFileName', 'flush', 'rename']);
    expect(jsonDecode(await config.readAsString()), after);
    expect(namesIn(temp), unorderedEquals([configFileName, lockFileName]));
  });

  group('a failed save keeps the old config and cleans up:', () {
    const error = FileSystemException('disk full');

    Future<void> writeHalf(File file, String contents) async {
      await file.writeAsString(contents.substring(0, contents.length ~/ 2));
      throw error;
    }

    for (final (name, wrap) in <(String, File Function(File))>[
      (
        'the write stops halfway',
        (real) => ObservedFile(real, onWrite: writeHalf),
      ),
      (
        'the rename fails',
        (real) => ObservedFile(real, onRename: (_) async => throw error),
      ),
    ]) {
      test(name, () async {
        await config.writeAsString(before);
        io.wrapWrites = wrap;

        await expectLater(save(), throwsA(same(error)));

        expect(await config.readAsString(), before);
        expect(namesIn(temp), unorderedEquals([configFileName, lockFileName]));

        io.wrapConfig = io.wrapTemp = null;
        await save();
        expect(jsonDecode(await config.readAsString()), after);
      });
    }

    test('the temp file cannot be opened', () async {
      await config.writeAsString(before);
      // Thư mục trùng tên làm lần ghi thật lỗi.
      final blocker = Directory(tempFile.path);
      await blocker.create();

      await expectLater(save(), throwsA(isA<FileSystemException>()));
      expect(await config.readAsString(), before);

      await blocker.delete();
      await save();
      expect(jsonDecode(await config.readAsString()), after);
    });
  });

  posixGroup('a temp file left by a crash', () {
    test('is 600 before new content is written, and does not leak into it',
        () async {
      await config.writeAsString(before);
      // Dài hơn nội dung mới: phần thừa không được sót lại.
      await tempFile.writeAsString('{"old": "${'x' * 5000}');
      await chmod('644', tempFile);
      final modesAtWrite = <String>[];
      io.wrapWrites = (real) => ObservedFile(real,
          onWrite: (file, _) async => modesAtWrite.add(await modeOf(file)));

      await save();

      expect(modesAtWrite, ['600']);
      expect(jsonDecode(await config.readAsString()), after);
      expect(await modeOf(config), '600');
      expect(await tempFile.exists(), isFalse);
    });

    test('gives nothing new to a process that still holds it open', () async {
      await tempFile.writeAsString('stale');
      await chmod('644', tempFile);
      final held = await tempFile.open();
      addTearDown(held.close);

      await save();

      expect(utf8.decode(await held.read(100000)), 'stale');
      expect(jsonDecode(await config.readAsString()), {
        'projects': [one],
      });
    });
  });

  posixGroup('the temp file', () {
    // Tạo rồi mới chmod thì có một khoảng hở. Isolate kia đọc quyền liên tục,
    // nhanh hơn nhiều lần thời gian chạy một lệnh chmod.
    test('is never readable by others, not even while it is created', () async {
      final ready = ReceivePort();
      final done = ReceivePort();
      final stopPath = p.join(temp.path, 'stop');
      await Isolate.spawn(
          _recordModes, (tempFile.path, stopPath, ready.sendPort, done.sendPort));
      await ready.first;

      for (var i = 0; i < 20; i++) {
        await StorageService.createPrivateFile(tempFile.path);
      }
      await File(stopPath).create();

      expect(await done.first, {'600'});
      expect(await tempFile.length(), 0);
    });
  });

  // Regression test cho bug: config sai cú pháp được đọc như config rỗng, nên lần
  // lưu kế tiếp xóa sạch nội dung mà người dùng vẫn sửa lại được.
  group('a config that is not valid JSON', () {
    const secret = 'fake-token'; // secret-allow: chuỗi giả
    const broken = '{"projects": [{"path": "/p/old", "token": "$secret"}],}\n';
    const saved = {
      'projects': [one],
    };

    List<File> copiesIn(Directory dir) => [
          for (final name in namesIn(dir))
            if (name.contains('.corrupt-')) File(p.join(dir.path, name)),
        ];

    posixGroup('is kept', () {
      test('once, readable by the owner only, and its content is not logged',
          () async {
        final logs = <String>[];
        final original = debugPrint;
        debugPrint = (message, {wrapWidth}) => logs.add(message ?? '');
        addTearDown(() => debugPrint = original);
        await config.writeAsString(broken);
        await chmod('644', config);

        await save();

        final copy = copiesIn(temp).single;
        expect(p.basename(copy.path), startsWith('$configFileName.corrupt-'));
        expect(await copy.readAsString(), broken);
        expect(await modeOf(copy), '600');
        expect(jsonDecode(await config.readAsString()), saved);
        expect(await modeOf(config), '600');
        expect(logs, [contains(copy.path)]);
        expect(logs.single, isNot(contains(secret)));

        await save();
        expect(copiesIn(temp).map((file) => file.path), [copy.path]);
      });

      test('next to the target when the config is a symlink', () async {
        final dir = await Directory(p.join(temp.path, 'dotfiles')).create();
        final target = File(p.join(dir.path, 'real.json'));
        await target.writeAsString(broken);
        final link = await Link(config.path).create(target.path);

        await save();

        expect(await link.target(), target.path);
        expect(await copiesIn(dir).single.readAsString(), broken);
        expect(jsonDecode(await target.readAsString()), saved);
        expect(namesIn(temp),
            unorderedEquals([configFileName, 'dotfiles', lockFileName]));
      });
    });

    test('stays in place when it cannot be moved, and the save fails',
        () async {
      const error = FileSystemException('move refused');
      await config.writeAsString(broken);
      io.wrapConfig =
          (real) => ObservedFile(real, onRename: (_) async => throw error);

      await expectLater(save(), throwsA(same(error)));

      expect(await config.readAsString(), broken);
      expect(namesIn(temp), unorderedEquals([configFileName, lockFileName]));
    });

    for (final (name, content) in [
      ('valid', before),
      ('empty', ''),
      ('blank', ' \n'),
      ('missing', null),
    ]) {
      test('is the only kind that is copied: $name', () async {
        if (content != null) await config.writeAsString(content);

        await save();

        expect(namesIn(temp), unorderedEquals([configFileName, lockFileName]));
      });
    }
  });

  posixGroup('a symlinked config', () {
    test('whose target is missing: creates the target, keeps the link',
        () async {
      final target = File(p.join(temp.path, 'later.json'));
      await Link(config.path).create(target.path);

      await save();

      expect(await FileSystemEntity.isLink(config.path), isTrue);
      expect(jsonDecode(await target.readAsString()), {
        'projects': [one],
      });
      expect(await modeOf(target), '600');
      expect(namesIn(temp),
          unorderedEquals([configFileName, 'later.json', lockFileName]));
    });

    for (final (name, linkTo) in <(String, String Function(String))>[
      ('absolute', (path) => path),
      ('relative', (path) => p.relative(path, from: temp.path)),
    ]) {
      test('keeps its $name link; the target gets the content and mode 600',
          () async {
        final dir = await Directory(p.join(temp.path, 'dotfiles')).create();
        final target = File(p.join(dir.path, 'real.json'));
        await target.writeAsString(before);
        await chmod('644', target);
        final link = await Link(config.path).create(linkTo(target.path));
        final linkedTo = await link.target();

        await save();

        expect(await FileSystemEntity.isLink(config.path), isTrue);
        expect(await link.target(), linkedTo);
        expect(jsonDecode(await target.readAsString()), after);
        expect(await modeOf(target), '600');
        expect(namesIn(dir), ['real.json']);
        expect(await tempFile.exists(), isFalse);
      });
    }
  });

  // Các test trên chỉ an toàn khi mọi thao tác mới của lần lưu đều bị chặn.
  test('paths outside the temp folder are refused before touching the disk',
      () async {
    final outside = await Directory.systemTemp.createTemp('oac_outside_');
    addTearDown(() => outside.delete(recursive: true));
    final target = p.join(outside.path, configFileName);
    await tempFile.writeAsString('new');

    await isolated(() async {
      expect(() => File('$target.tmp'), throwsStateError);
      expect(() => FileSystemEntity.isLink(target), throwsStateError);
      // `real.json`: config là symlink thì file đích có thể mang tên bất kỳ.
      for (final name in [configFileName, tempFileName, 'real.json']) {
        await expectLater(
            File(p.join(temp.path, name)).rename('$target.corrupt-1'),
            throwsStateError);
      }
      expect(() => StorageService.createPrivateFile('$target.tmp'),
          throwsStateError);
    });

    expect(namesIn(outside), isEmpty);
    expect(await tempFile.readAsString(), 'new');
  });
}
