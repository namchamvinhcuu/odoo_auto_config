import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'redirect_config_io.dart';

/// Thêm vài file hệ thống mà code cần đọc: mỗi path trong [files] được chuyển sang
/// file mang tên kia trong thư mục tạm. Mọi path khác vẫn bị chặn.
base class MappedConfigIO extends RedirectConfigIO {
  MappedConfigIO(super.tempDir, this.files);

  final Map<String, String> files;

  /// true = `launch.json` không bao giờ trả lời `exists()`, nên
  /// `ProjectInfoDialog` không bao giờ tới bước hỏi docker/Postgres thật.
  bool launchJsonHangs = false;

  /// true = đã có ai đó hỏi `launch.json` trong lúc nó không trả lời. Chờ điều này
  /// rồi mới tắt [launchJsonHangs]: dialog hỏi sau lúc đó thì nhận được câu trả
  /// lời, rồi hỏi docker/Postgres thật.
  bool launchJsonAsked = false;

  /// true = path tương đối trỏ vào một chỗ không tồn tại trong thư mục tạm, thay vì
  /// bị chặn. Mục không có path trong config làm app tìm `.git` và thư mục ''.
  bool allowRelative = false;

  String _relative(String path) => allowRelative && p.isRelative(path)
      ? p.join(tempDir, 'no-such-dir', path)
      : path;

  @override
  File createFile(String path) {
    if (launchJsonHangs && p.basename(path) == 'launch.json') {
      launchJsonAsked = true;
      return _HangingFile();
    }
    return super.createFile(switch (files[path]) {
      final name? => p.join(tempDir, name),
      null => _relative(path),
    });
  }

  @override
  Directory createDirectory(String path) =>
      super.createDirectory(_relative(path));
}

class _HangingFile extends Fake implements File {
  @override
  Future<bool> exists() => Completer<bool>().future;
}

/// File mà `NginxService` đọc khi sửa nginx: file hosts, và các chỗ tìm docker
/// (không có, nên lệnh là `docker`, đi vào `NginxService.runCommand` giả).
final nginxSystemFiles = {
  '/etc/hosts': 'hosts',
  for (final path in [
    '/usr/local/bin/docker',
    '/opt/homebrew/bin/docker',
    '${Platform.environment['HOME']}/.orbstack/bin/docker',
    '/Applications/Docker.app/Contents/Resources/bin/docker',
    '/Applications/OrbStack.app/Contents/MacOS/xbin/docker',
  ])
    path: 'no-docker',
};
