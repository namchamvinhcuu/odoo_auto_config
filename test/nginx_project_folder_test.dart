// Regression test cho bug C11/C12: "Create nginx project" ghi đè project nginx đã có,
// và xóa cấu hình thì xóa cả thư mục cha dù đó không phải project nginx. Phần giao
// diện của C12 nằm trong `nginx_settings_two_windows_test.dart`.
//
// File là thật, trong thư mục tạm. `mkcert` là bản giả: bản thật sửa kho chứng chỉ
// của máy. Không có gì ở đây đọc config của app.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/models/command_result.dart';
import 'package:odoo_auto_config/services/new_folder.dart';
import 'package:odoo_auto_config/services/nginx_service.dart';
import 'package:path/path.dart' as p;

import 'support/folders.dart';

void main() {
  const failed = CommandResult(exitCode: 1, stdout: '', stderr: 'no CA');

  late String temp;
  late String root;

  setUp(() async {
    final created = await Directory.systemTemp.createTemp('oac_nginx_folder_');
    addTearDown(() => created.delete(recursive: true));
    temp = await created.resolveSymbolicLinks();
    root = p.join(temp, 'nginx');
  });

  group('NginxService.initProject', () {
    /// Kết quả của `mkcert -install` và của lệnh tạo chứng chỉ.
    late CommandResult install;
    late CommandResult cert;
    late int commands;

    setUp(() {
      install = cert = const CommandResult(exitCode: 0, stdout: '', stderr: '');
      commands = 0;
      final original = NginxService.runCommand;
      addTearDown(() => NginxService.runCommand = original);
      NginxService.runCommand = (_, args) async {
        commands++;
        if (args.contains('-install')) return install;
        // mkcert ghi chứng chỉ trước khi báo lỗi.
        File(args[args.indexOf('-cert-file') + 1]).writeAsStringSync('cert');
        return cert;
      };
    });

    Future<String> init() => NginxService.initProject(
          baseDir: temp,
          folderName: 'nginx',
          domain: '.x.test',
          onOutput: (_) {},
        );

    test('refuses an existing project and keeps every byte of it', () async {
      final before = fill(root, {
        'nginx.conf': '# mine\n',
        'docker-compose.yml': 'services: {} # mine\n',
        '.gitignore': 'mine\n',
        'conf.d/demo.conf': 'server {}\n',
        'certs/x.pem': '\x00\xff',
      });

      await expectLater(
          init(),
          throwsA(isA<FolderTakenException>()
              .having((e) => e.path, 'path', root)));

      expect(snapshot(root), before);
      expect(commands, 0);
    });

    for (final exists in [false, true]) {
      test(
          'a mkcert failure leaves '
          '${exists ? 'the empty folder that was there' : 'no folder'}, '
          'and a retry works', () async {
        if (exists) Directory(root).createSync();
        final before = snapshot(temp);
        cert = failed;

        await expectLater(init(), throwsA(isA<Exception>()));
        expect(commands, 2);
        expect(snapshot(temp), before);

        cert = install;
        expect(await init(), root);
        expect(
            snapshot(root).keys,
            unorderedEquals([
              'conf.d',
              'certs',
              'certs/x.test+4.pem',
              'nginx.conf',
              'docker-compose.yml',
              '.gitignore',
            ]));
      });
    }
  });

  group('NginxService.projectRoot is', () {
    for (final (confDir, expected) in [
      ('/srv/nginx/conf.d', '/srv/nginx'),
      ('/srv/nginx/conf.d/', '/srv/nginx'),
      // Không phải `conf.d`: thư mục cha không phải của nginx.
      ('/srv/my-conf.d', '/srv/my-conf.d'),
      ('/srv/sites', '/srv/sites'),
    ]) {
      test('$expected for $confDir',
          () => expect(NginxService.projectRoot(confDir), expected));
    }
  });

  group('NginxService.deleteProject', () {
    for (final (name, files) in [
      ('nginx.conf', {'conf.d/a.conf': 'a', 'src/main.py': 'work'}),
      ('conf.d', {'nginx.conf': 'a', 'src/main.py': 'work'}),
      ('a folder named conf.d', {'nginx.conf': 'a', 'conf.d': 'a file'}),
    ]) {
      test('keeps a folder without $name', () async {
        final before = fill(root, files);

        expect(await NginxService.deleteProject(root), isFalse);

        expect(snapshot(root), before);
      });
    }

    test('deletes a project, but not what its links point to', () async {
      final outside = p.join(temp, 'outside');
      final before = fill(outside, userFiles);
      fill(root, {'nginx.conf': 'a', 'conf.d/a.conf': 'a', 'certs/x.pem': 'x'});
      Link(p.join(root, 'html')).createSync(outside);
      Link(p.join(root, 'conf.d', 'b.conf'))
          .createSync(p.join(outside, 'odoo.conf'));

      expect(await NginxService.deleteProject(root), isTrue);

      expect(Directory(root).existsSync(), isFalse);
      expect(snapshot(outside), before);
    });

    test('has nothing to do when the folder is gone', () async {
      expect(await NginxService.deleteProject(root), isTrue);
    });

    for (final end in ['', '/']) {
      test('deletes the link, not the project, for a link given as "link$end"',
          () async {
        final before = fill(root, {
          'nginx.conf': 'a',
          'conf.d/a.conf': 'a',
          'certs/x.pem': 'x',
        });
        final link = p.join(temp, 'link');
        Link(link).createSync(root);

        expect(await NginxService.deleteProject('$link$end'), isTrue);

        expect(snapshot(temp).keys, isNot(contains('link')));
        expect(snapshot(root), before);
      });
    }

    for (final inConfDir in [false, true]) {
      test(
          'a delete that failed halfway, in '
          '${inConfDir ? 'conf.d' : 'another folder'}, can be repeated',
          () async {
        fill(root, {
          'nginx.conf': 'a',
          'docker-compose.yml': 'a',
          for (final name in ['conf.d', 'certs', 'data', 'html', 'modules'])
            '$name/x': 'x',
        });
        // Thư mục được liệt kê sau cùng (trên APFS là `data`): xóa theo thứ tự đó
        // thì `nginx.conf` đã mất trước khi gặp lỗi.
        final folder = inConfDir
            ? p.join(root, 'conf.d')
            : Directory(root)
                .listSync()
                .whereType<Directory>()
                .map((dir) => dir.path)
                .lastWhere((path) => p.basename(path) != 'conf.d');
        lockFolder(folder);

        await expectLater(NginxService.deleteProject(root),
            throwsA(isA<FileSystemException>()));
        expect(Directory(folder).existsSync(), isTrue);

        unlockFolder(folder);
        expect(await NginxService.deleteProject(root), isTrue);
        expect(Directory(root).existsSync(), isFalse);
      });
    }
  });
}
