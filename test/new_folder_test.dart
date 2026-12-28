// Regression test cho bug A1/C4/D1: app ghi đè hoặc xóa cả một thư mục mà nó không
// tạo ra. `NewFolder` là chốt chung của mọi chỗ tạo thư mục. Mọi file là thật, trong
// thư mục tạm.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/models/folder_structure_config.dart';
import 'package:odoo_auto_config/services/folder_structure_service.dart';
import 'package:odoo_auto_config/services/new_folder.dart';
import 'package:path/path.dart' as p;

import 'support/folders.dart';

void main() {
  late String temp;
  late String path;

  setUp(() async {
    final created = await Directory.systemTemp.createTemp('oac_new_folder_');
    addTearDown(() => created.delete(recursive: true));
    temp = await created.resolveSymbolicLinks();
    path = p.join(temp, 'target');
  });

  /// Source của odoo, nằm ngoài thư mục được tạo.
  Map<String, String> writeSource() =>
      fill(p.join(temp, 'source'), {'odoo-bin': '#!/bin/sh\n', 'a/b.py': 'b\n'});

  group('NewFolder.claim refuses, and changes nothing, when the path is', () {
    for (final (name, make) in <(String, void Function())>[
      ('a folder with files', () => fill(path, userFiles)),
      ('a folder with only a hidden file', () => fill(path, {'.env': 'A=1'})),
      ('a folder with only an empty folder',
          () => Directory(p.join(path, 'sub')).createSync(recursive: true)),
      ('a file', () => File(path).writeAsStringSync('mine')),
      ('a link to a folder with files', () {
        fill(p.join(temp, 'real'), userFiles);
        Link(path).createSync(p.join(temp, 'real'));
      }),
      ('a link to a file', () {
        File(p.join(temp, 'real')).writeAsStringSync('mine');
        Link(path).createSync(p.join(temp, 'real'));
      }),
      ('a broken link', () => Link(path).createSync(p.join(temp, 'real'))),
    ]) {
      test(name, () async {
        make();
        final before = snapshot(temp);

        // Có dấu / ở cuối thì hệ điều hành báo file và link hỏng là không tồn tại.
        for (final given in [path, '$path/']) {
          await expectLater(
              NewFolder.claim(given),
              throwsA(isA<FolderTakenException>()
                  .having((e) => e.path, 'path', path)));
        }

        expect(snapshot(temp), before);
      });
    }
  });

  test('NewFolder.claim refuses a path that is not full or goes back up',
      () async {
    fill(path, userFiles);
    final before = snapshot(temp);

    for (final given in [
      // Trống cho tới khi có thư mục `missing`: sau đó là chính `target`.
      p.join(temp, 'missing', '..', 'target'),
      'no-such-folder',
    ]) {
      await expectLater(
          NewFolder.claim(given),
          throwsA(isA<FileSystemException>()
              .having((e) => e.path, 'path', given)));
    }

    expect(snapshot(temp), before);
  });

  group('NewFolder.undo leaves what was there before claim, for', () {
    for (final (name, make) in <(String, void Function())>[
      ('a missing folder', () {}),
      ('an empty folder', () => Directory(path).createSync()),
      ('a folder Finder has shown', () => fill(path, {'.DS_Store': '\x00\xff'})),
      ('a link to an empty folder', () {
        Directory(p.join(temp, 'real')).createSync();
        Link(path).createSync(p.join(temp, 'real'));
      }),
    ]) {
      test(name, () async {
        writeSource();
        make();
        final before = snapshot(temp);

        final folder = await NewFolder.claim(path);
        expect(snapshot(temp), before, reason: 'claim creates nothing');
        // Chưa kịp tạo gì đã lỗi.
        await folder.undo();
        expect(snapshot(temp), before);

        fill(path, {'odoo.conf': 'x', '.vscode/launch.json': '{}'});
        Link(p.join(path, 'odoo')).createSync(p.join(temp, 'source'));
        Link(p.join(path, 'bin')).createSync(p.join(temp, 'source/odoo-bin'));
        Link(p.join(path, '.vscode/odoo')).createSync(p.join(temp, 'source'));
        await folder.undo();

        expect(snapshot(temp), before);
        // Tạo lại được.
        await NewFolder.claim(path);
      });
    }
  });

  group('FolderStructureService, when the odoo link cannot be created,', () {
    Future<void> generate(String source) async => expectLater(
        FolderStructureService().generate(FolderStructureConfig(
          baseDirectory: temp,
          projectName: 'target',
          odooSourcePath: source,
          odooVersion: 17,
        )),
        throwsA(isA<SymlinkPermissionException>()));

    test('keeps every byte of a folder that was there before', () async {
      final source = p.join(temp, 'source');
      writeSource();
      // Một file tên `odoo` chiếm chỗ của link.
      fill(path, {...userFiles, 'odoo': 'mine\n'});
      final before = snapshot(temp);

      await generate(source);

      expect(snapshot(temp), before);
    });

    test('removes the folder it created', () async {
      // Path dài quá giới hạn của hệ điều hành: không tạo được link.
      await generate('/${'x' * 5000}');

      expect(snapshot(temp), isEmpty);
    });
  });
}
