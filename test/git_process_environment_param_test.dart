// Test hành vi cho tham số `environment` mới của `runGit` (token GitHub đi qua
// env của process con, không qua argv/URL — xem GitTokenService.authEnv).
// Cùng kỹ thuật với git_process_env_test.dart: trỏ `executable` vào chương trình
// in env (`env` POSIX / `cmd /c set` Windows) rồi đọc stdout. Không mạng, token giả.
// Chỉ so từng biến: in cả môi trường ra log là lộ token của máy.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/services/git_process.dart';
import 'package:odoo_auto_config/services/git_token_service.dart';

({String exe, List<String> args}) get _envDumper => Platform.isWindows
    ? (exe: 'cmd', args: ['/c', 'set'])
    : (exe: 'env', args: <String>[]);

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('git_process_envparam_'));
  tearDown(() {
    if (tmp.existsSync()) tmp.deleteSync(recursive: true);
  });

  Future<String> dump({Map<String, String>? environment}) async {
    final d = _envDumper;
    final r = await runGit(d.args,
        workingDir: tmp.path, executable: d.exe, environment: environment);
    return r.stdout as String;
  }

  /// Mọi giá trị của biến [name] trong [out]; rỗng nếu không có biến đó.
  List<String> valuesOf(String name, String out) => [
        for (final line in out.split(RegExp(r'\r?\n')))
          if (line.startsWith('$name=')) line.substring(name.length + 1),
      ];

  test('caller variables reach the child process', () async {
    final out = await dump(environment: {'ODOO_AUTO_CFG_PROBE': 'probe-value'});
    expect(valuesOf('ODOO_AUTO_CFG_PROBE', out), ['probe-value']);
  });

  test('GIT_TERMINAL_PROMPT=0 is kept when the caller adds other variables',
      () async {
    final out = await dump(environment: {'ODOO_AUTO_CFG_PROBE': '1'});
    expect(valuesOf('GIT_TERMINAL_PROMPT', out), ['0']);
    expect(out.toLowerCase().contains('path='), isTrue,
        reason: 'parent env must still be inherited');
  });

  test('no environment argument: behaves as before (prompt off, no probe)',
      () async {
    final out = await dump();
    expect(valuesOf('GIT_TERMINAL_PROMPT', out), ['0']);
    expect(valuesOf('ODOO_AUTO_CFG_PROBE', out), isEmpty);
  });

  test('a caller value for GIT_TERMINAL_PROMPT overrides the default',
      () async {
    final out = await dump(environment: {'GIT_TERMINAL_PROMPT': '1'});
    expect(valuesOf('GIT_TERMINAL_PROMPT', out), ['1']);
  });

  test('authEnv variables reach the child; token not in plaintext', () async {
    const token = 'ghp_FAKEenvtoken0001';
    final out = await dump(environment: GitTokenService.authEnv(token));
    expect(valuesOf('GIT_CONFIG_COUNT', out), ['1']);
    expect(valuesOf('GIT_CONFIG_KEY_0', out), ['http.extraheader']);
    expect(valuesOf('GIT_CONFIG_VALUE_0', out),
        [startsWith('Authorization: Basic ')]);
    expect(out.contains(token), isFalse);
    expect(valuesOf('GIT_TERMINAL_PROMPT', out), ['0']);
  });
}
