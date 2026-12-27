// `OdooServerService.killTree` với tiến trình thật, xem `support/fake_odoo.dart`.
// Regression test cho bug C5: nó trả về khi server còn sống, nên lần khởi động sau
// gặp lại server cũ.
@TestOn('!windows')
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/services/odoo_server_service.dart';

import 'support/fake_odoo.dart';

void main() {
  late FakeOdoo odoo;
  late String demo;

  setUp(() async {
    odoo = await FakeOdoo.create();
    demo = odoo.project('demo');
  });

  Future<Process> start([List<String> options = const []]) async {
    final process = await OdooServerService.start(
        python: perl,
        odooBin: odoo.script,
        args: odoo.args(demo, options),
        workingDirectory: demo);
    // Không ai đọc thì tiến trình có thể kẹt ở lần ghi log.
    unawaited(process.stdout.drain<void>());
    unawaited(process.stderr.drain<void>());
    await odoo.waitUp(demo, process.pid);
    return process;
  }

  /// Trả về thời gian chạy; server phải đã thoát lúc `killTree` trả về.
  Future<Duration> kill(Process process) async {
    int? code;
    unawaited(process.exitCode.then((value) => code = value));
    final elapsed = Stopwatch()..start();
    await OdooServerService.killTree(process);
    elapsed.stop();
    expect(code, isNotNull, reason: 'server chưa thoát');
    // Gửi SIGKILL trong 3 giây là lời hứa của `killTree`.
    expect(elapsed.elapsed, lessThan(const Duration(seconds: 3)));
    return elapsed.elapsed;
  }

  test('a server that stops on SIGTERM is not killed', () async {
    final process = await start(['term=50']);

    await kill(process);

    expect(await process.exitCode, 0);
    expect(odoo.clean(demo), {process.pid});
  });

  test('a server that ignores SIGTERM is killed after the grace period',
      () async {
    final process = await start(['term=ignore']);

    final elapsed = await kill(process);

    expect(await process.exitCode, -ProcessSignal.sigkill.signalNumber);
    expect(elapsed, greaterThanOrEqualTo(const Duration(milliseconds: 800)));
    expect(odoo.alive(), isEmpty);
  });

  test('a worker that ignores SIGTERM dies although its server exits at once',
      () async {
    final process = await start(['worker=ignore']);
    await waitFor('worker', () => odoo.workers(demo).isNotEmpty);
    expect(odoo.alive(), {process.pid, ...odoo.workers(demo)});

    await kill(process);

    await odoo.waitDead();
  });

  test('a worker gets SIGTERM too', () async {
    final process = await start(['term=ignore', 'worker=50']);
    await waitFor('worker', () => odoo.workers(demo).isNotEmpty);

    await kill(process);

    expect(odoo.clean(demo), odoo.workers(demo));
    await odoo.waitDead();
  });

  test('a worker created during the grace period dies too', () async {
    final process = await start(['respawn=1']);

    await kill(process);

    expect(odoo.workers(demo), isNotEmpty);
    await odoo.waitDead();
  });

  test('a server that already exited is fine', () async {
    final process = await start(['term=ignore']);
    process.kill(ProcessSignal.sigkill);
    await process.exitCode;

    expect(await kill(process), lessThan(const Duration(seconds: 2)));
  });
}
