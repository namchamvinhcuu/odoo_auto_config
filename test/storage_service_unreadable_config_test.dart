// Regression test cho bug: config sai cú pháp được đọc như config rỗng mà không
// báo gì, nên người dùng chỉ thấy danh sách trống. `unreadableConfig` nay cho biết
// file nào đang giữ dữ liệu. Báo sai path thì hại hơn là không báo.
//
// Chạy trên file thật trong thư mục tạm, xem `support/redirect_config_io.dart`.

@Timeout(Duration(seconds: 20))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/main.dart';
import 'package:odoo_auto_config/providers/odoo_projects_provider.dart';
import 'package:odoo_auto_config/providers/unreadable_config_provider.dart';
import 'package:odoo_auto_config/services/storage_service.dart';
import 'package:path/path.dart' as p;

import 'support/redirect_config_io.dart';

/// File config có nội dung đọc được do test quyết định, theo số lần đã đọc.
class _ReadHook extends ObservedFile {
  _ReadHook(super.real, this.onRead);

  final Future<String> Function(int count, String content) onRead;
  int _count = 0;

  @override
  Future<Uint8List> readAsBytes() async => utf8
      .encode(await onRead(++_count, utf8.decode(await super.readAsBytes())));
}

/// File config chạy [beforeRead] ngay trước mỗi lần đọc nội dung.
class _BeforeRead extends ObservedFile {
  _BeforeRead(super.real, this.beforeRead);

  final Future<void> Function(int count) beforeRead;
  int _count = 0;

  @override
  Future<Uint8List> readAsBytes() async {
    await beforeRead(++_count);
    return super.readAsBytes();
  }
}

/// Mọi dạng config mà app không dùng được.
final _rejected = <String, List<int>>{
  'invalid JSON': utf8.encode('{"projects": [{"path": "/p/old"}],}\n'),
  // JSON vẫn đúng: chỉ byte 0xFF là sai.
  'invalid UTF-8': [
    ...utf8.encode('{"settings": {"a": "'),
    0xFF,
    ...utf8.encode('"}}'),
  ],
  'a top-level list': utf8.encode('[{"path": "/p/old"}]'),
  'a top-level null': utf8.encode('null'),
  'settings as a list': utf8.encode('{"settings": [1]}'),
  for (final key in ['registered_venvs', 'profiles', 'projects', 'workspaces'])
    ...{
      '$key as an object': utf8.encode('{"$key": {"path": "/p/old"}}'),
      '$key with an entry that is not an object':
          utf8.encode('{"$key": [{"path": "/p/old"}, "/p/older"]}'),
    },
};

/// Mọi dạng hợp lệ dễ bị nhầm là hỏng.
final _accepted = <String, List<int>>{
  'unknown keys': utf8.encode('{"future": [1], "settings": {"new": [2]}}'),
  'no sections': utf8.encode('{}'),
  'null sections': utf8.encode('{"settings": null, "registered_venvs": null, '
      '"profiles": null, "projects": null, "workspaces": null}'),
  'empty lists': utf8.encode('{"registered_venvs": [], "profiles": [], '
      '"projects": [], "workspaces": []}'),
  'a UTF-8 BOM': [0xEF, 0xBB, 0xBF, ...utf8.encode('{"future": 1}')],
};

void main() {
  const valid = '{"projects": []}';
  const broken = '{"projects": [{"path": "/p/old"}],}\n';
  const one = {'path': '/p/one'};

  final source = StorageService.unreadableConfig;

  late Directory temp;
  late File config;
  late RedirectConfigIO io;

  /// Mọi giá trị đã báo, để bắt cả báo cáo chỉ thoáng hiện.
  late List<UnreadableConfig?> seen;
  void record() => seen.add(source.value);

  Future<T> isolated<T>(Future<T> Function() body) =>
      IOOverrides.runWithIOOverrides(body, io);

  Future<void> load() => isolated(StorageService.loadProjects);
  Future<void> save() => isolated(() => StorageService.addProject(one));

  UnreadableConfig inPlace() => (path: config.path, movedAside: false);

  List<String> copies() => [
        for (final entity in temp.listSync())
          if (entity.path.contains('.corrupt-')) entity.path,
      ];

  /// Ghi config hỏng rồi lưu đè lên; trả về báo cáo về bản đã giữ lại.
  Future<UnreadableConfig> breakAndSave() async {
    await config.writeAsString(broken);
    await save();
    return source.value!;
  }

  /// Hỏng lần nữa rồi được sửa tại chỗ.
  Future<void> breakAndFix() async {
    await config.writeAsString(broken);
    await load();
    expect(source.value, inPlace());
    await config.writeAsString(valid);
    await load();
  }

  setUp(() async {
    final created = await Directory.systemTemp.createTemp('oac_unreadable_');
    temp = Directory(await created.resolveSymbolicLinks());
    addTearDown(() => temp.delete(recursive: true));
    config = File(p.join(temp.path, configFileName));
    io = RedirectConfigIO(temp.path)..checkRedirected();

    StorageService.resetUnreadableConfig();
    addTearDown(StorageService.resetUnreadableConfig);
    seen = [];
    source.addListener(record);
    addTearDown(() => source.removeListener(record));
  });

  group('loading', () {
    test('a broken config reports the config itself', () async {
      await config.writeAsString(broken);

      await load();

      expect(seen, [inPlace()]);
      expect(await config.readAsString(), broken);
    });

    for (final (name, content) in [
      ('valid', valid),
      ('empty', ''),
      ('blank', ' \n'),
      ('missing', null),
    ]) {
      test('a config that is $name reports nothing', () async {
        if (content != null) await config.writeAsString(content);

        await load();

        expect(seen, isEmpty);
      });

      test('a config that is $name clears the report of a broken one',
          () async {
        await config.writeAsString(broken);
        await load();
        expect(source.value, inPlace());

        content == null
            ? await config.delete()
            : await config.writeAsString(content);
        await load();

        expect(source.value, isNull);
      });
    }

    // Regression test cho bug: file biến mất giữa lúc kiểm tra và lúc đọc thì
    // lần đọc ném `PathNotFoundException`.
    group('a config that disappears', () {
      void deleteBeforeRead(int read) => io.wrapConfig =
          (real) => _BeforeRead(real, (count) async {
                if (count == read) await real.delete();
              });

      for (final (name, read) in [('first read', 1), ('retry', 2)]) {
        test('before the $name loads as empty', () async {
          await config.writeAsString(broken);
          deleteBeforeRead(read);

          expect(await isolated(StorageService.loadProjects), isEmpty);
          expect(await config.exists(), isFalse);
          expect(seen, isEmpty);
        });
      }

      test('before the first read clears an earlier report', () async {
        await config.writeAsString(broken);
        await load();
        expect(source.value, inPlace());
        deleteBeforeRead(1);

        await load();

        expect(source.value, isNull);
      });
    });

    group('a partial read whose retry succeeds', () {
      setUp(() async {
        await config.writeAsString(valid);
        io.wrapConfig = (real) => _ReadHook(
            real, (count, content) async => count == 1 ? '{"pro' : content);
      });

      test('reports nothing', () async {
        await load();
        expect(seen, isEmpty);
      });

      test('clears an earlier report', () async {
        source.value = inPlace();
        await load();
        expect(source.value, isNull);
      });
    });
  });

  // Regression test cho bug: lần đọc lại lỗi thì config được coi như rỗng, và lần
  // lưu đó thay cả file bằng một config gần như trống.
  test('a save fails when the retry after a partial read cannot read the file',
      () async {
    const error = FileSystemException('read refused');
    const content = '{"projects":  [{"path": "/p/old"}], "unknownKey": 42}\n';
    await config.writeAsString(content);
    // Chỉ hai lần đọc đầu bị hỏng, để lần lưu sai không bị chặn ở bước sau.
    var reads = 0;
    io.wrapConfig = (real) => _ReadHook(
        real,
        (_, content) async => switch (++reads) {
              1 => content.substring(0, 10),
              2 => throw error,
              _ => content,
            });

    await expectLater(save(), throwsA(same(error)));

    expect(reads, 2);
    expect(await config.readAsString(), content);
    expect(copies(), isEmpty);
    expect(seen, isEmpty);
  });

  _rejected.forEach((name, bytes) {
    group('a config with $name', () {
      setUp(() => config.writeAsBytes(bytes));

      test('loads as empty, is reported in place, and a save keeps its bytes',
          () async {
        expect(await isolated(StorageService.loadProjects), isEmpty);
        expect(source.value, inPlace());
        expect(await config.readAsBytes(), bytes);

        await save();

        expect(source.value, (path: copies().single, movedAside: true));
        expect(await File(copies().single).readAsBytes(), bytes);
        expect(jsonDecode(await config.readAsString()), {
          'projects': [one],
        });
      });

      // `main` chờ các lần đọc này trước `runApp`: một lỗi là app không mở.
      test('does not stop the app from starting', () async {
        final container = ProviderContainer();
        addTearDown(container.dispose);

        await isolated(() => loadPreferences(container));

        expect(container.read(odooProjectsProvider).value!.projects, isEmpty);
        expect(container.read(unreadableConfigProvider), inPlace());
      });
    });
  });

  _accepted.forEach((name, bytes) {
    test('a config with $name is neither reported nor moved', () async {
      await config.writeAsBytes(bytes);
      final before = jsonDecode(utf8.decode(bytes)) as Map;

      await load();
      await save();

      expect(seen, isEmpty);
      expect(copies(), isEmpty);
      expect(jsonDecode(await config.readAsString()), {
        ...before,
        'projects': [one],
      });
    });
  });

  test('a copy is reported again once a second breakage is fixed in place',
      () async {
    final copy = await breakAndSave();

    await breakAndFix();

    expect(source.value, copy);
  });

  test('dismissing a copy keeps the report of a config still in place',
      () async {
    final copy = await breakAndSave();
    await config.writeAsString(broken);
    await load();

    StorageService.dismissKeptCopy(copy.path);

    expect(source.value, inPlace());
  });

  test('the original name of a copy is its name without the last mark', () {
    for (final (path, name) in [
      ('/a.corrupt-1/$configFileName.corrupt-2026', configFileName),
      ('/a/real.json.corrupt-1.corrupt-2', 'real.json.corrupt-1'),
      ('/a/$configFileName', configFileName),
    ]) {
      expect(StorageService.originalNameOf(path), name);
    }
  });

  group('saving over a broken config', () {
    UnreadableConfig copyIn(Directory dir) => (
          path: dir
              .listSync()
              .map((entity) => entity.path)
              .singleWhere((path) => path.contains('.corrupt-')),
          movedAside: true,
        );

    test('reports the copy that holds the old bytes, and keeps reporting it',
        () async {
      await config.writeAsString(broken);

      await save();

      final copy = copyIn(temp);
      expect(source.value, copy);
      expect(await File(source.value!.path).readAsString(), broken);

      await load();
      await save();
      await config.delete();
      await load();
      expect(source.value, copy);
    });

    test('reports the copy next to the target when the config is a symlink',
        () async {
      final dir = await Directory(p.join(temp.path, 'dotfiles')).create();
      final target = File(p.join(dir.path, 'real.json'));
      await target.writeAsString(broken);
      await Link(config.path).create(target.path);

      await save();

      expect(source.value, copyIn(dir));
      expect(await File(source.value!.path).readAsString(), broken);
    }, testOn: '!windows'); // tạo symlink trên Windows cần quyền riêng

    test('is not reported as moved when the move fails', () async {
      const error = FileSystemException('move refused');
      await config.writeAsString(broken);
      io.wrapConfig =
          (real) => ObservedFile(real, onRename: (_) async => throw error);

      await expectLater(save(), throwsA(same(error)));

      expect(seen, [inPlace()]);
      expect(await config.readAsString(), broken);
    });

    test('reports the copy even when the save fails after the move', () async {
      const error = FileSystemException('disk error');
      await config.writeAsString(broken);
      io.wrapTemp =
          (real) => ObservedFile(real, onRename: (_) async => throw error);

      await expectLater(save(), throwsA(same(error)));

      expect(source.value, copyIn(temp));
      expect(await File(source.value!.path).readAsString(), broken);
    });

    // Một cửa sổ tải lại (8 lần đọc cùng lúc) đúng lúc đang lưu: lần đọc cũ còn
    // giữ nội dung hỏng và báo sau lần lưu. Báo đó trỏ vào config mới, rồi lần
    // đọc tốt kế tiếp xóa luôn, nên người dùng không biết bản cũ nằm ở đâu.
    test('keeps the report when a load that began earlier ends later',
        () async {
      await config.writeAsString(broken);
      final retryRead = Completer<void>();
      final release = Completer<void>();
      io.wrapConfig = (real) => _ReadHook(real, (count, content) async {
            if (count == 2) {
              retryRead.complete();
              await release.future;
            }
            return content;
          });
      final loading = load();
      await retryRead.future;
      io.wrapConfig = null;

      final saving = save();
      // Có giới hạn, để test không treo nếu sau này lần đọc cũng giữ khóa.
      await Future.any([saving, Future.delayed(const Duration(seconds: 2))]);
      release.complete();
      await loading;
      await saving;

      final copy = copyIn(temp);
      expect(source.value, copy);
      await load();
      expect(source.value, copy);
    });
  });

  // Lần lưu dừng ở giữa hai lần đổi tên: bản hỏng đã chuyển đi, config mới chưa
  // có, và đúng lúc đó một lần đọc đã qua bước kiểm tra file tồn tại.
  test('a load between the two renames of a save does not fail', () async {
    await config.writeAsString(broken);
    final aboutToRead = Completer<void>();
    final read = Completer<void>();
    io.wrapConfig = (real) => _BeforeRead(real, (_) async {
          aboutToRead.complete();
          await read.future;
        });
    final loading = isolated(StorageService.loadProjects);
    await aboutToRead.future;

    io.wrapConfig = null;
    final movedAside = Completer<void>();
    final finish = Completer<void>();
    io.wrapTemp = (real) => ObservedFile(real, onRename: (_) async {
          movedAside.complete();
          await finish.future;
        });
    final saving = save();
    await movedAside.future;
    expect(await config.exists(), isFalse);

    read.complete();
    expect(await loading, isEmpty);
    final copy = (path: copies().single, movedAside: true);
    expect(source.value, copy);

    finish.complete();
    await saving;
    expect(source.value, copy);
    expect(await isolated(StorageService.loadProjects), [one]);
  });

  group('provider', () {
    late ProviderContainer container;

    UnreadableConfig? shown() => container.read(unreadableConfigProvider);
    void dismiss() =>
        container.read(unreadableConfigProvider.notifier).dismiss();

    setUp(() {
      container = ProviderContainer();
      addTearDown(container.dispose);
    });

    test('shows what was reported before it was first built', () async {
      await config.writeAsString(broken);
      await load();

      expect(shown(), inPlace());
    });

    test('follows the reports that come later', () async {
      expect(shown(), isNull);

      await config.writeAsString(broken);
      await load();
      expect(shown(), inPlace());

      await config.writeAsString(valid);
      await load();
      expect(shown(), isNull);
    });

    group('after a dismiss', () {
      setUp(() async {
        await config.writeAsString(broken);
        await load();
        expect(shown(), inPlace());
        dismiss();
        expect(shown(), isNull);
      });

      test('stays hidden while the same broken file is read again', () async {
        await load();
        await load();
        expect(shown(), isNull);
      });

      test('shows the copy that a save makes', () async {
        await save();
        expect(shown(), source.value);
        expect(shown()!.movedAside, isTrue);
      });

      test('shows a new breakage after a fix', () async {
        await config.writeAsString(valid);
        await load();
        expect(shown(), isNull);

        await config.writeAsString(broken);
        await load();
        expect(shown(), inPlace());
      });
    });

    group('with copies moved aside', () {
      test('shows the newest, then the older one, then nothing', () async {
        final older = await breakAndSave();
        final newest = await breakAndSave();
        expect(newest.path, isNot(older.path));

        expect(shown(), newest);
        dismiss();
        expect(shown(), older);
        dismiss();
        expect(shown(), isNull);

        await load();
        await breakAndFix();
        expect(shown(), isNull);
      });

      test('does not bring a dismissed one back with a later copy', () async {
        await breakAndSave();
        shown();
        dismiss();
        final later = await breakAndSave();

        expect(shown(), later);
        dismiss();
        expect(shown(), isNull);
      });

      test('keeps one when the config in place is dismissed', () async {
        final copy = await breakAndSave();
        await config.writeAsString(broken);
        await load();
        expect(shown(), inPlace());

        dismiss();
        await load();
        expect(shown(), isNull);

        await config.writeAsString(valid);
        await load();
        expect(shown(), copy);
      });
    });

    test('stops listening when it is disposed', () {
      source.removeListener(record);
      // ignore: invalid_use_of_protected_member
      bool isListenedTo() => source.hasListeners;
      expect(isListenedTo(), isFalse);

      shown();
      expect(isListenedTo(), isTrue);

      container.dispose();
      expect(isListenedTo(), isFalse);
    });
  });
}
