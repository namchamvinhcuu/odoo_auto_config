// Cho widget test chạy `StorageService` và quét thư mục trên file thật. Gọi mọi thứ
// bên trong `tester.runAsync`: ở ngoài, I/O thật không bao giờ xong.

import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/services/storage_service.dart';

class _Abort implements Exception {}

/// Vẽ lại cho tới khi [done], hoặc báo lỗi sau khoảng 10 giây.
Future<void> pumpUntil(
    WidgetTester tester, String what, bool Function() done) async {
  for (var i = 0; i < 500; i++) {
    await tester.pump(const Duration(milliseconds: 50));
    if (done()) return;
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
  fail('Chờ quá lâu: $what');
}

/// Chờ các lần lưu đã gọi: xếp hàng sau chúng rồi tự hủy, nên không ghi gì.
Future<void> savesDone() => expectLater(
    StorageService.updateSettings((_) => throw _Abort()),
    throwsA(isA<_Abort>()));
