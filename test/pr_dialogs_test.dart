// Hai dialog tạo pull request không push gì khi repo đang ở nhánh khác với nhánh trên màn
// hình, và không khóa mãi khi thư mục của repo mất. Các test nằm trong `support/pr_dialogs_main.dart` và chạy bằng `flutter test`
// riêng: app tìm `gh` qua PATH, thứ chỉ đặt được cho một tiến trình mới.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'support/fake_gh.dart';

void main() {
  // Hai lần chạy: gộp lại thì quá lâu khi máy bận.
  for (final (dialog, rows) in [
    ('CreatePRDialog', 28),
    ('RepoCreatePRDialog', 31),
  ]) {
    test(
        '$dialog with a fake gh',
        () => runWithFakeGh('pr_dialogs_main.dart',
            group: dialog,
            rows: rows,
            script: '[ "\$1" != pr ] || echo https://example.invalid/pull/1'),
        skip: Platform.isWindows,
        timeout: const Timeout(Duration(minutes: 3)));
  }
}
