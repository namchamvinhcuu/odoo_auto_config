// Regression test cho việc theo dõi file config: lần lưu nay đổi tên file tạm
// thành file config, nên cửa sổ khác của app nhận sự kiện tạo (macOS) hoặc di
// chuyển (Linux/Windows) chứ không còn là sự kiện sửa.
//
// Chạy trong thư mục tạm, xem `support/redirect_config_io.dart`.

@Timeout(Duration(seconds: 30))
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/services/storage_service.dart';
import 'package:path/path.dart' as p;

import 'support/redirect_config_io.dart';

class _UnreadableFile extends ObservedFile {
  _UnreadableFile(super.real);

  @override
  Uint8List readAsBytesSync() => throw const FileSystemException('denied');
}

/// Còn đó lúc kiểm tra, mất trước lúc đọc.
class _VanishedFile extends ObservedFile {
  _VanishedFile(super.real);

  @override
  Future<Uint8List> readAsBytes() async =>
      throw PathNotFoundException(path, const OSError());
}

void main() {
  late Directory temp;
  late String configPath;
  late RedirectConfigIO io;
  late int changes;

  void startWatcher() => IOOverrides.runWithIOOverrides(
      () => StorageService.startConfigWatcher(() => changes++), io);

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('oac_config_watcher_');
    addTearDown(() => temp.delete(recursive: true));
    addTearDown(StorageService.stopConfigWatcher);
    configPath = p.join(temp.path, configFileName);
    io = RedirectConfigIO(temp.path)..checkRedirected();
    changes = 0;
  });

  // Sự kiện giả, vì mỗi hệ điều hành chỉ phát một phần các dạng này.
  group('event', () {
    late StreamController<FileSystemEvent> events;

    setUp(() {
      events = StreamController(sync: true);
      io.fakeEvents = events.stream;
    });

    String at(String name) => p.join(temp.path, name);

    for (final (name, event, expected) in <(
      String,
      FileSystemEvent Function(),
      int,
    )>[
      (
        'temp file moved onto the config',
        () => FileSystemMoveEvent(at(tempFileName), false, configPath),
        1,
      ),
      (
        'config created',
        () => FileSystemCreateEvent(configPath, false),
        1,
      ),
      (
        'config modified in place',
        () => FileSystemModifyEvent(configPath, false, true),
        1,
      ),
      (
        'config moved away',
        () => FileSystemMoveEvent(configPath, false, at('backup.json')),
        0,
      ),
      (
        'move without a destination',
        () => FileSystemMoveEvent(at(tempFileName), false, null),
        0,
      ),
      (
        'config deleted',
        () => FileSystemDeleteEvent(configPath, false),
        0,
      ),
      (
        'temp file created',
        () => FileSystemCreateEvent(at(tempFileName), false),
        0,
      ),
      (
        'another file whose name ends like the config',
        () => FileSystemModifyEvent(at('old_$configFileName'), false, true),
        0,
      ),
    ]) {
      testWidgets('$name: ${expected == 1 ? 'reported once' : 'ignored'}',
          (tester) async {
        startWatcher();

        events
          ..add(event())
          ..add(event());
        await tester.pump(const Duration(milliseconds: 499));
        expect(changes, 0);
        await tester.pump(const Duration(milliseconds: 1));

        expect(changes, expected);
      });
    }

    // Regression test cho bug: mọi thay đổi của cửa sổ khác trong vòng 1 giây sau
    // một lần lưu của chính cửa sổ này đều bị bỏ qua, nên nó giữ dữ liệu cũ.
    group('with saves of this window:', () {
      late File config;

      setUp(() => config = File(configPath)..writeAsStringSync('{}'));

      void notify() => events.add(FileSystemCreateEvent(configPath, false));

      Future<T> isolated<T>(Future<T> Function() body) =>
          IOOverrides.runWithIOOverrides(body, io);

      Future<void> save([String path = '/p/own']) =>
          isolated(() => StorageService.addProject({'path': path}));

      /// Lâu hơn 500 ms mà `StorageService` gom sự kiện.
      Future<void> settle() =>
          Future<void>.delayed(const Duration(milliseconds: 700));

      Future<void> expectNextOwnSaveIsIgnored() async {
        final before = changes;
        await save('/p/next');
        notify();
        await settle();
        expect(changes, before, reason: 'the next own save');
      }

      test('a change by another window 300 ms after one is reported once',
          () async {
        startWatcher();
        await save();
        notify();
        await Future<void>.delayed(const Duration(milliseconds: 300));

        config.writeAsStringSync('{"other": 1}');
        notify();
        await settle();

        expect(changes, 1);
        await expectNextOwnSaveIsIgnored();
      });

      // Sự kiện tới sau lần lưu, như khi hệ điều hành gộp hoặc phát trễ: lúc đó
      // file đã đúng bằng nội dung cửa sổ này vừa ghi.
      for (final (name, change) in <(String, void Function())>[
        ('changed', () => config.writeAsStringSync('{"other": 1}')),
        ('removed', () => config.deleteSync()),
      ]) {
        for (final load in [false, true]) {
          test(
              'one made over a config that another window $name is reported'
              '${load ? ', also after an ordinary load' : ''}', () async {
            startWatcher();

            change();
            if (load) await isolated(StorageService.loadSettings);
            await save();
            notify();
            await settle();

            expect(changes, 1);
            await expectNextOwnSaveIsIgnored();
          });
        }
      }

      // Regression test cho bug: file đã trở lại như cũ khi hết thời gian gom sự
      // kiện nên không được báo, còn phần đã đọc giữa chừng thì hiện dữ liệu sai.
      for (final (name, change, restore)
          in <(String, void Function(), void Function())>[
        (
          'changed',
          () => config.writeAsStringSync('{"other": 1}'),
          () => config.writeAsStringSync('{}'),
        ),
        (
          'moved away',
          () => config.renameSync('$configPath.bak'),
          () => File('$configPath.bak').renameSync(configPath),
        ),
        (
          'moved away just before the read',
          () => io.wrapConfig = _VanishedFile.new,
          () => io.wrapConfig = null,
        ),
      ]) {
        test('a config that was $name during a load, then restored, is reported',
            () async {
          startWatcher();

          change();
          await isolated(StorageService.loadSettings);
          restore();
          notify();
          await settle();

          expect(changes, 1);
          await expectNextOwnSaveIsIgnored();
        });
      }

      // Regression test cho bug: lần tải lại có thể đọc file trước khi lần lưu
      // đang chạy thay nó, rồi sự kiện của lần lưu đó lại bị bỏ qua.
      test('one still running when a change is reported is reported too',
          () async {
        final writing = Completer<void>();
        final release = Completer<void>();
        startWatcher();
        config.writeAsStringSync('{"other": 1}');
        notify();
        io.wrapTemp = (real) => ObservedFile(real, onWrite: (_, _) async {
              writing.complete();
              await release.future;
            });
        final saving = save();
        await writing.future;
        await settle();
        expect(changes, 1);

        io.wrapTemp = null;
        release.complete();
        await saving;
        notify();
        await settle();

        expect(changes, 2);
        await expectNextOwnSaveIsIgnored();
      });

      test('one that failed is no longer running', () async {
        const error = FileSystemException('disk full');
        startWatcher();
        io.wrapTemp =
            (real) => ObservedFile(real, onWrite: (_, _) async => throw error);
        await expectLater(save(), throwsA(same(error)));
        io.wrapTemp = null;

        config.writeAsStringSync('{"other": 1}');
        notify();
        await settle();

        expect(changes, 1);
        await expectNextOwnSaveIsIgnored();
      });

      test('one after a load of the known content is ignored', () async {
        startWatcher();
        await isolated(StorageService.loadSettings);

        await expectNextOwnSaveIsIgnored();
      });

      test('one made before the watcher starts does not count', () async {
        config.writeAsStringSync('{"unseen": 1}');
        await save();
        startWatcher();

        await expectNextOwnSaveIsIgnored();
      });

      test('the one that creates the config is ignored', () async {
        config.deleteSync();
        startWatcher();

        await expectNextOwnSaveIsIgnored();
      });

      test('a config that cannot be read is reported', () async {
        io.wrapConfig = _UnreadableFile.new;
        startWatcher();

        notify();
        await settle();

        expect(changes, 1);
      });
    });
  });

  // Ghi bằng tiến trình khác qua `sh`.
  final posixGroup = Platform.isWindows ? (_, _) {} : group;

  posixGroup('real files', () {
    /// Tên các file có sự kiện, do một watcher độc lập ghi lại.
    late Set<String> seen;

    Future<void> until(bool Function() done) async {
      while (!done()) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
    }

    /// Lâu hơn 500 ms mà `StorageService` gom sự kiện.
    Future<void> settle() =>
        Future<void>.delayed(const Duration(milliseconds: 800));

    /// Chạy ở tiến trình khác, `$1` là path của config.
    Future<void> otherProcess(String script) async {
      final result = await Process.run('sh', ['-c', script, 'sh', configPath]);
      expect(result.exitCode, 0, reason: '${result.stderr}');
    }

    setUp(() async {
      await File(configPath).writeAsString('{}');
      startWatcher();
      seen = {};
      final watcher = temp.watch().listen((event) {
        seen.add(p.basename(event.path));
        // Linux báo đổi tên là một sự kiện mang cả hai tên, macOS thì không.
        final target = event is FileSystemMoveEvent ? event.destination : null;
        if (target != null) seen.add(p.basename(target));
      });
      addTearDown(watcher.cancel);
      // Chờ tới khi sự kiện thật sự tới nơi, rồi bỏ những gì `setUp` gây ra.
      final ready = File(p.join(temp.path, 'ready'));
      while (!seen.contains('ready')) {
        await ready.writeAsString('x');
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      await settle();
      changes = 0;
      seen.clear();
    });

    for (final (name, script) in [
      (
        'renames a file onto the config',
        r'''printf '{"a":1}' > "$1.tmp" && mv "$1.tmp" "$1"''',
      ),
      ('writes the config in place', r'''printf '{"a":1}' > "$1"'''),
    ]) {
      test('another process $name: reported', () async {
        await otherProcess(script);
        await until(() => changes > 0);
      });
    }

    test('changes to the temp and lock files alone are ignored', () async {
      await otherProcess(r'''echo x > "$1.tmp"; echo x > "${1%/*}/.lock"''');

      await until(() => seen.containsAll([tempFileName, lockFileName]));
      await settle();

      expect(changes, 0);
    });

    test('its own save is ignored, a later change by another process is not',
        () async {
      await IOOverrides.runWithIOOverrides(
          () => StorageService.addProject({'path': '/p/one'}), io);
      await until(() => seen.contains(configFileName));
      await settle();
      expect(changes, 0);

      await otherProcess(r'''printf '{}' > "$1"''');
      await until(() => changes > 0);
    });
  });
}
