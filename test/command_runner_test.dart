// Regression test for D19 in `CommandRunner`: one byte that is not UTF-8 made a command
// that worked a failure, and hid why another one failed.

@TestOn('!windows')
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/services/command_runner.dart';

void main() {
  for (final code in [0, 3]) {
    test('output that is not UTF-8 is kept, exit code $code', () async {
      final result = await CommandRunner.run('sh', [
        '-c',
        "printf 'caf\\351 ok\\n'; printf 'x\\377 bad\\n' >&2; exit $code",
      ]);

      expect(result.isSuccess, code == 0);
      expect((result.exitCode, result.stdout, result.stderr),
          (code, 'caf\uFFFD ok', 'x\uFFFD bad'));
    });
  }
}
