// In ra `InstanceService.appImagePath`, rồi các cửa sổ của chương trình này.
// `instance_service_test.dart` biên dịch file này thành một chương trình riêng, vì câu
// trả lời tùy vào nơi chương trình nằm và tên của nó.

import 'dart:io';

import 'package:odoo_auto_config/services/instance_service.dart';

Future<void> main() async {
  stdout.writeln(InstanceService.appImagePath);
  stdout.writeln((await InstanceService.livePids()).join(' '));
}
