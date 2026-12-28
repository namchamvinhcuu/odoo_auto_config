// Cho widget test chạy `StorageService` và quét thư mục trên file thật. Gọi mọi thứ
// bên trong `tester.runAsync`: ở ngoài, I/O thật không bao giờ xong.

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/services/storage_service.dart';
import 'package:path/path.dart' as p;

class _Abort implements Exception {}

/// Gọi trong `setUpAll` của test đo overflow: font mặc định của test rộng gần gấp đôi
/// chữ thật.
Future<void> loadRoboto() async {
  TestWidgetsFlutterBinding.ensureInitialized();
  final fonts = p.join(Platform.environment['FLUTTER_ROOT']!, 'bin', 'cache',
      'artifacts', 'material_fonts');
  final roboto = FontLoader('Roboto');
  for (final weight in ['Regular', 'Medium', 'Bold']) {
    final bytes = File(p.join(fonts, 'Roboto-$weight.ttf')).readAsBytesSync();
    roboto.addFont(Future.value(ByteData.sublistView(bytes)));
  }
  await roboto.load();
}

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
