// Phần chạy trong tiến trình riêng của `app_shutdown_test.dart`: mở một server Odoo
// giả có worker, rồi thoát thật bằng `AppShutdown`.

import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/providers/odoo_servers_provider.dart';
import 'package:odoo_auto_config/services/app_shutdown.dart';
import 'package:odoo_auto_config/services/instance_service.dart';
import 'package:odoo_auto_config/services/storage_service.dart';
import 'package:path/path.dart' as p;

import 'fake_odoo.dart';

void main() {
  test('exits', () async {
    final root = Platform.environment['OAC_EXIT_ROOT'];
    // Config ở đây là file thật trong HOME, nên HOME phải là thư mục tạm.
    if (root == null || Platform.environment['HOME'] != p.join(root, 'home')) {
      throw StateError('Chỉ chạy từ app_shutdown_test.dart');
    }
    final odoo = FakeOdoo.at(root);
    final demo = odoo.project('demo');
    final servers =
        ProviderContainer().read(runningServersProvider.notifier);
    AppShutdown.stopServers = servers.stopAll;
    await InstanceService.register();
    await servers.launch(demo,
        odoo.config(demo, options: ['term=ignore', 'worker=ignore']));
    await waitFor(
        'server và worker',
        () =>
            odoo.servers(demo).isNotEmpty && odoo.workers(demo).isNotEmpty);
    unawaited(StorageService.addProject({'path': '/p/one'}));

    await AppShutdown.run();
    File(p.join(root, 'returned')).createSync();
  });
}
