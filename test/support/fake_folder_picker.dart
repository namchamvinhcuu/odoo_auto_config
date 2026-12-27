import 'package:file_picker/file_picker.dart';

/// Thay hộp thoại chọn thư mục của hệ điều hành: luôn trả về [path]. Gán vào
/// `FilePicker.platform`; ngoài app thật chưa có bản nào ở đó để trả lại.
class FakeFolderPicker extends FilePicker {
  FakeFolderPicker(this.path);

  final String path;

  @override
  Future<String?> getDirectoryPath({
    String? dialogTitle,
    bool lockParentWindow = false,
    String? initialDirectory,
  }) async =>
      path;
}
