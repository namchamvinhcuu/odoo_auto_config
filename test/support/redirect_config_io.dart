// Chuyển file config thật của app sang thư mục tạm cho các test chạy
// `StorageService` trên file thật.
//
// ── An toàn ──
// `File` trả về báo path tạm, nên cả `chmod` thật cũng chỉ chạm file tạm. Path
// nào nằm ngoài thư mục tạm thì ném lỗi trước khi chạm đĩa.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

const configFileName = 'odoo_auto_config.json';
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

  /// Bọc file khóa.
  File Function(File real)? wrapLock;

  /// Dừng test nếu config thật chưa được chuyển sang thư mục tạm.
  void checkRedirected() {
    final redirected = IOOverrides.runWithIOOverrides(
        () => File(p.join(liveConfigDir, configFileName)).path, this);
    if (redirected != p.join(tempDir, configFileName)) {
      throw StateError('Config không được chuyển sang thư mục tạm, dừng test.');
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
      _ => null,
    };
    return wrap?.call(real) ?? real;
  }

  @override
  Directory createDirectory(String path) => super.createDirectory(_map(path));

  @override
  Future<FileStat> stat(String path) => super.stat(_map(path));
}

/// File thật, thêm chỗ quan sát lúc ghi và chỗ giả lỗi.
class ObservedFile extends Fake implements File {
  ObservedFile(this._real, {this.onWrite, this.statError, String? reportedPath})
      : path = reportedPath ?? _real.path;

  final File _real;

  /// Chạy trước khi ghi; ném lỗi thì file giữ nguyên.
  final Future<void> Function(File real, String contents)? onWrite;
  final Object? statError;

  /// `chmod` nhận path này.
  @override
  final String path;

  @override
  Directory get parent => _real.parent;

  @override
  Future<bool> exists() => _real.exists();

  @override
  Future<File> create({bool recursive = false, bool exclusive = false}) =>
      _real.create(recursive: recursive, exclusive: exclusive);

  @override
  Future<FileStat> stat() async {
    if (statError case final error?) throw error;
    return _real.stat();
  }

  @override
  Future<String> readAsString({Encoding encoding = utf8}) =>
      _real.readAsString(encoding: encoding);

  @override
  Future<File> writeAsString(String contents,
      {FileMode mode = FileMode.write,
      Encoding encoding = utf8,
      bool flush = false}) async {
    await onWrite?.call(_real, contents);
    return _real.writeAsString(contents,
        mode: mode, encoding: encoding, flush: flush);
  }
}
