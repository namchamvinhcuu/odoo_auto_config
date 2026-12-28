import 'dart:async';

import 'package:file_picker/file_picker.dart';

/// Thay hộp thoại chọn thư mục của hệ điều hành: luôn trả về [path]. Gán vào
/// `FilePicker.platform`; ngoài app thật chưa có bản nào ở đó để trả lại.
class FakeFolderPicker extends FilePicker {
  FakeFolderPicker(this.path, {this.hold});

  final String path;

  /// The user is still choosing until this completes.
  final Completer<void>? hold;

  bool asked = false;

  @override
  Future<String?> getDirectoryPath({
    String? dialogTitle,
    bool lockParentWindow = false,
    String? initialDirectory,
  }) async {
    asked = true;
    await hold?.future;
    return path;
  }

  /// [path] is then a file.
  @override
  Future<FilePickerResult?> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    bool allowCompression = false,
    int compressionQuality = 0,
    bool allowMultiple = false,
    bool withData = false,
    bool withReadStream = false,
    bool lockParentWindow = false,
    bool readSequential = false,
  }) async {
    asked = true;
    await hold?.future;
    return FilePickerResult([PlatformFile(name: 'picked', size: 0, path: path)]);
  }
}
