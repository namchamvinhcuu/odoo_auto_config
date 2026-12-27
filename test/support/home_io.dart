import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'redirect_config_io.dart';

/// Thêm thư mục của `InstanceService`, thứ `HomeScreen` đọc khi mở và app dọn khi
/// thoát: nó nằm trong thư mục tạm.
base class HomeIO extends RedirectConfigIO {
  HomeIO(super.tempDir);

  static final _instances = p.join(liveConfigDir, 'instances');

  late final instancesDir = p.join(tempDir, 'instances');

  /// Khác null = file đăng ký của cửa sổ này bị hỏi tới thì gọi hàm này, và chờ nó.
  Future<void> Function()? onInstanceFile;

  @override
  File createFile(String path) {
    if (p.dirname(path) != _instances) return super.createFile(path);
    final file = super.createFile(p.join(instancesDir, p.basename(path)));
    final gate = onInstanceFile;
    return gate != null && p.basename(path) == '$pid.json'
        ? _GatedFile(file, gate)
        : file;
  }

  @override
  Directory createDirectory(String path) =>
      super.createDirectory(path == _instances ? instancesDir : path);
}

class _GatedFile extends ObservedFile {
  _GatedFile(super.real, this.gate);

  final Future<void> Function() gate;

  @override
  Future<bool> exists() async {
    await gate();
    return super.exists();
  }
}
