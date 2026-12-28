// Chụp nội dung một thư mục, để so từng byte trước và sau một thao tác không được
// phép đụng tới nó. Chạy được cả khi `IOOverrides.global` đang chuyển hướng config;
// chỉ dùng cho path trong thư mục tạm.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

T _onDisk<T>(T Function() body) {
  final io = IOOverrides.current;
  IOOverrides.global = null;
  try {
    return body();
  } finally {
    IOOverrides.global = io;
  }
}

/// Mọi thứ trong [root], theo path tương đối: nội dung của file (latin1, nên mỗi
/// byte là một ký tự), đích của link, hoặc `<folder>`. Không đi vào link.
Map<String, String> snapshot(String root) => _onDisk(() => {
      for (final entity
          in Directory(root).listSync(recursive: true, followLinks: false))
        p.relative(entity.path, from: root): switch (entity) {
          File() => latin1.decode(entity.readAsBytesSync()),
          Link() => '-> ${entity.targetSync()}',
          _ => '<folder>',
        },
    });

/// Tạo [files] (path tương đối → nội dung, mỗi ký tự một byte) trong [root], cùng
/// các thư mục cha. Trả về bản chụp của [root].
Map<String, String> fill(String root, Map<String, String> files) {
  _onDisk(() {
    for (final MapEntry(key: name, value: text) in files.entries) {
      File(p.join(root, name))
        ..parent.createSync(recursive: true)
        ..writeAsBytesSync(latin1.encode(text));
    }
  });
  return snapshot(root);
}

/// Project của người dùng: có file ẩn, file nhị phân và file rỗng.
const userFiles = {
  'odoo.conf': '; mine\nadmin_passwd = secret\n',
  'addons/mod/work.py': 'print("work")\n',
  'addons/mod/icon.png': '\x89PNG\x00\xff\x00',
  '.git/HEAD': 'ref: refs/heads/dev\n',
  'ignore_repos.txt': '',
};

void _chmod(String mode, String path) =>
    expect(Process.runSync('chmod', [mode, path]).exitCode, 0);

/// Không xóa được gì ngay trong [dir] cho tới [unlockFolder] hoặc hết test. Với
/// [mode] '000' thì cũng không đọc được nó.
void lockFolder(String dir, {String mode = '555'}) {
  _chmod(mode, dir);
  addTearDown(() {
    if (_onDisk(() => Directory(dir).existsSync())) unlockFolder(dir);
  });
}

void unlockFolder(String dir) => _chmod('755', dir);

/// [dir] không còn ở chỗ cũ, hoặc với [file] thì ở đó giờ là một file. Hàm trả về đặt nó
/// lại như trước.
void Function() takeAway(String dir, {bool file = false}) {
  Directory(dir).renameSync('$dir.away');
  if (file) File(dir).writeAsStringSync('');
  return () {
    if (file) File(dir).deleteSync();
    Directory('$dir.away').renameSync(dir);
  };
}

/// Lỗi mà app nhận được khi chạy git trong một thư mục như vậy.
Matcher noFolder({bool file = false}) => contains(file
    ? 'ProcessException: Not a directory'
    : 'ProcessException: No such file or directory');

/// Script `sh` chạy được, thay cho một chương trình thật.
String writeScript(String path, String body) {
  fill(p.dirname(path), {p.basename(path): '#!/bin/sh\n$body\n'});
  _chmod('755', path);
  return path;
}
