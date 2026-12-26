// Regression test cho 2 bug trong `lib/services/nginx_service.dart`:
//
// 1. `checkPort` gọi `lsof -i :P -sTCP:LISTEN`: `-sTCP` không lọc UDP, nên một
//    socket UDP (QUIC) bị báo là đang chiếm port và app đề nghị kill nhầm
//    process vô can.
// 2. `_validateSettings` chỉ chặn `domainSuffix == null`; suffix rỗng (và sau
//    đó là suffix chỉ gồm dấu chấm) lọt qua, conf bị ghi đè với domain hỏng
//    `<sub>.`.
//
// ── An toàn (phần 2) ──
// `setupOdoo`/`setupGeneric`/`removeNginx` khi đi tiếp sẽ sửa /etc/hosts (có
// quyền admin) và reload docker. `IOOverrides` chỉ cho đọc file config giả
// trong thư mục tạm; mọi `File` khác ném `_BlockedFile`. File conf luôn được
// chạm TRƯỚC bước hosts/docker, nên kể cả khi guard bị gỡ, lời gọi dừng ở đó.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/services/nginx_service.dart';
import 'package:path/path.dart' as p;

class _BlockedFile implements Exception {
  _BlockedFile(this.path);
  final String path;
  @override
  String toString() => '_BlockedFile: $path';
}

void main() {
  group('checkPort (lsof thật)', () {
    test('chỉ có socket UDP trên port → không báo đang dùng', () async {
      final udp = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      addTearDown(udp.close);

      final result = await NginxService.checkPort(udp.port);

      expect(result, (inUse: false, process: null, pid: null));
    });

    test('có TCP listener → báo đúng pid của process đang nghe', () async {
      final tcp = await ServerSocket.bind(InternetAddress.anyIPv4, 0);
      addTearDown(tcp.close);

      final result = await NginxService.checkPort(tcp.port);

      expect(result.inUse, isTrue);
      expect(result.pid, pid);
      expect(result.process, isNotEmpty);
    });

    test('UDP và TCP cùng port, khác process → pid là của TCP listener',
        () async {
      final udp = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      addTearDown(udp.close);
      final listener =
          await Process.start('nc', ['-l', '127.0.0.1', '${udp.port}']);
      addTearDown(() async {
        listener.kill();
        await listener.exitCode;
      });

      // Chờ nc kịp listen (tối đa ~5 giây).
      var result = await NginxService.checkPort(udp.port);
      for (var i = 0; i < 50 && !result.inUse; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
        result = await NginxService.checkPort(udp.port);
      }

      expect(result.inUse, isTrue);
      expect(result.pid, listener.pid);
    });

    test('port trống → không báo đang dùng', () async {
      final probe = await ServerSocket.bind(InternetAddress.anyIPv4, 0);
      final port = probe.port;
      await probe.close();

      final result = await NginxService.checkPort(port);

      expect(result, (inUse: false, process: null, pid: null));
    });
  },
      skip: Platform.isWindows
          ? 'Nhánh Windows dùng netstat, không dùng lsof'
          : false);

  group('domainSuffix rỗng', () {
    const oldConf = '# conf cũ, không được đổi\n';
    late Directory tmp;
    late File config;
    late File conf;
    late int configReads;
    late List<String> blocked;

    setUp(() async {
      tmp = await Directory.systemTemp.createTemp('nginx_suffix_test_');
      config = File(p.join(tmp.path, 'fake_config.json'));
      conf = File(p.join(tmp.path, 'demo.conf'));
      await conf.writeAsString(oldConf);
      configReads = 0;
      blocked = [];
      final original = NginxService.runCommand;
      addTearDown(() => NginxService.runCommand = original);
      NginxService.runCommand = (executable, args) async =>
          throw StateError('Lệnh bị chặn trong test: $executable $args');
    });

    tearDown(() => tmp.delete(recursive: true));

    Future<Object?> errorOf(
        Future<Object?> Function() call, String suffix) async {
      await config.writeAsString(jsonEncode({
        'settings': {
          'nginx': {
            'confDir': tmp.path,
            'domainSuffix': suffix,
            'containerName': 'khong-ton-tai-nginx-test',
          },
        },
      }));
      return IOOverrides.runZoned(
        () async {
          try {
            await call();
            return null;
          } catch (e) {
            return e;
          }
        },
        createFile: (path) {
          if (p.basename(path) == 'odoo_auto_config.json') {
            configReads++;
            return config;
          }
          blocked.add(path);
          throw _BlockedFile(path);
        },
      );
    }

    final calls = <String, Future<Object?> Function()>{
      'setupOdoo': () => NginxService.setupOdoo(
          subdomain: 'demo', httpPort: 8069, longpollingPort: 8072),
      'setupGeneric': () =>
          NginxService.setupGeneric(subdomain: 'demo', port: 3000),
      'removeNginx': () async {
        await NginxService.removeNginx('demo');
        return null;
      },
    };

    calls.forEach((name, call) {
      for (final suffix in ['', '  \t', '.', '..', ' . ']) {
        test('$name với suffix ${jsonEncode(suffix)} → ném lỗi, giữ nguyên conf',
            () async {
          final error = await errorOf(call, suffix);

          expect(error.toString(),
              contains('Nginx settings not configured'));
          expect(blocked, isEmpty, reason: 'phải dừng trước khi chạm file nào');
          expect(await conf.readAsString(), oldConf);
        });
      }

      // Đối chứng: chứng minh config giả thật sự được đọc. Nếu không, map rỗng
      // cũng ném đúng thông báo trên và các test phía trên xanh giả.
      for (final suffix in ['.x.test', 'x.test']) {
        test('$name với suffix hợp lệ "$suffix" → qua validate, tới file conf',
            () async {
          final error = await errorOf(call, suffix);

          expect(configReads, 1);
          expect(error, isA<_BlockedFile>());
          expect(blocked, [conf.path]);
        });
      }
    });
  });
}
