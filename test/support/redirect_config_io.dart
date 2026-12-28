// Chuyển file config thật của app sang thư mục tạm cho các test chạy
// `StorageService` trên file thật.
//
// ── An toàn ──
// `File` trả về báo path tạm, nên cả `chmod` thật cũng chỉ chạm file tạm. Path
// nào nằm ngoài thư mục tạm thì ném lỗi trước khi chạm đĩa, kể cả đích của lệnh
// đổi tên file tạm thành file config.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/services/storage_service.dart';
import 'package:path/path.dart' as p;

const configFileName = 'odoo_auto_config.json';

/// Nội dung được ghi vào đây trước, rồi file được đổi tên thành file config.
const tempFileName = '$configFileName.tmp';
const lockFileName = '.lock';

final liveConfigDir = p.join(
  Platform.environment['HOME'] ?? Platform.environment['USERPROFILE'] ?? '.',
  '.config',
  'odoo_auto_config',
);

base class RedirectConfigIO extends IOOverrides {
  RedirectConfigIO(this.tempDir, {String? root}) : root = root ?? tempDir;

  final String tempDir;

  /// Path nằm ngoài thư mục này bị chặn.
  final String root;

  /// Bọc file config, để quan sát lúc ghi hoặc giả lỗi.
  File Function(File real)? wrapConfig;

  /// Bọc file tạm của một lần lưu.
  File Function(File real)? wrapTemp;

  /// Bọc file khóa.
  File Function(File real)? wrapLock;

  /// Khác null = `Directory.watch` phát các sự kiện này thay cho sự kiện thật.
  Stream<FileSystemEvent>? fakeEvents;

  /// Bọc mọi file mà nội dung config có thể được ghi vào.
  set wrapWrites(File Function(File real) wrap) {
    wrapConfig = wrap;
    wrapTemp = wrap;
  }

  /// Dừng test nếu config thật chưa được chuyển sang thư mục tạm. Gọi trong
  /// `setUp`: `createPrivateFile` chạy `sh`, thứ `IOOverrides` không chặn được,
  /// nên path của nó được kiểm tra riêng cho tới hết test.
  void checkRedirected() {
    final original = StorageService.createPrivateFile;
    addTearDown(() => StorageService.createPrivateFile = original);
    StorageService.createPrivateFile = (path) {
      if (!p.isWithin(root, path)) {
        throw StateError('Path bị chặn trong test: $path');
      }
      return original(path);
    };
    for (final name in [configFileName, tempFileName, lockFileName]) {
      final redirected = IOOverrides.runWithIOOverrides(
          () => File(p.join(liveConfigDir, name)).path, this);
      if (redirected != p.join(tempDir, name)) {
        throw StateError('$name không được chuyển sang thư mục tạm, dừng test.');
      }
    }
  }

  String _map(String path) {
    if (path == liveConfigDir) return tempDir;
    if (p.dirname(path) == liveConfigDir) {
      return p.join(tempDir, p.basename(path));
    }
    if (path == root || p.isWithin(root, path)) return path;
    throw StateError('Path bị chặn trong test: $path');
  }

  @override
  File createFile(String path) {
    final real = super.createFile(_map(path));
    final wrap = switch (p.basename(path)) {
      configFileName => wrapConfig,
      lockFileName => wrapLock,
      // Config là symlink thì file tạm mang tên của file đích.
      final name when name.endsWith('.tmp') => wrapTemp,
      _ => null,
    };
    // Luôn bọc, để đích của mọi lần đổi tên cũng bị kiểm tra.
    return (wrap ?? ObservedFile.new)(real);
  }

  @override
  Directory createDirectory(String path) => super.createDirectory(_map(path));

  @override
  Future<FileStat> stat(String path) => super.stat(_map(path));

  /// Không gọi `super`: bản của SDK bỏ ký tự kết thúc chuỗi của path nên không
  /// nhận ra symlink. Root zone không có override này, trừ khi nó được đặt cho
  /// mọi zone bằng `IOOverrides.global`.
  @override
  Future<FileSystemEntityType> fseGetType(String path, bool followLinks) {
    final mapped = _map(path);
    return Zone.root.run(() {
      final global = IOOverrides.current;
      IOOverrides.global = null;
      try {
        return FileSystemEntity.type(mapped, followLinks: followLinks);
      } finally {
        IOOverrides.global = global;
      }
    });
  }

  @override
  Stream<FileSystemEvent> fsWatch(String path, int events, bool recursive) =>
      fakeEvents?.where((event) => event.type & events != 0) ??
      super.fsWatch(_map(path), events, recursive);
}

/// File thật, thêm chỗ quan sát lúc ghi và chỗ giả lỗi.
class ObservedFile extends Fake implements File {
  ObservedFile(this._real,
      {this.onWrite,
      this.onFlush,
      this.onRename,
      this.statError,
      String? reportedPath})
      : path = reportedPath ?? _real.path;

  final File _real;

  /// Chạy trước khi ghi; ném lỗi thì file giữ nguyên.
  final Future<void> Function(File real, String contents)? onWrite;

  /// Chạy sau một lần ghi có `flush: true`.
  final void Function()? onFlush;

  /// Chạy trước khi đổi tên; ném lỗi thì không đổi.
  final Future<void> Function(File real)? onRename;
  final Object? statError;

  /// `chmod` nhận path này.
  @override
  final String path;

  @override
  Directory get parent => _real.parent;

  @override
  Future<bool> exists() => _real.exists();

  @override
  bool existsSync() => _real.existsSync();

  @override
  Future<File> create({bool recursive = false, bool exclusive = false}) =>
      _real.create(recursive: recursive, exclusive: exclusive);

  @override
  Future<FileStat> stat() async {
    if (statError case final error?) throw error;
    return _real.stat();
  }

  @override
  Future<int> length() => _real.length();

  @override
  Future<RandomAccessFile> open({FileMode mode = FileMode.read}) =>
      _real.open(mode: mode);

  @override
  Future<String> resolveSymbolicLinks() => _real.resolveSymbolicLinks();

  @override
  Future<String> readAsString({Encoding encoding = utf8}) =>
      _real.readAsString(encoding: encoding);

  @override
  Future<Uint8List> readAsBytes() => _real.readAsBytes();

  @override
  Uint8List readAsBytesSync() => _real.readAsBytesSync();

  @override
  Future<File> writeAsString(String contents,
      {FileMode mode = FileMode.write,
      Encoding encoding = utf8,
      bool flush = false}) async {
    await onWrite?.call(_real, contents);
    await _real.writeAsString(contents,
        mode: mode, encoding: encoding, flush: flush);
    if (flush) onFlush?.call();
    return this;
  }

  @override
  Future<File> rename(String newPath) async {
    // `File(...)` đi qua `RedirectConfigIO`, nên đích lạ ném lỗi ngay ở đây.
    final target = File(newPath).path;
    await onRename?.call(_real);
    return _real.rename(target);
  }

  @override
  Future<FileSystemEntity> delete({bool recursive = false}) =>
      _real.delete(recursive: recursive);
}
