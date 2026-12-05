// Test hành vi cho tham số `environment` mới của `runGit` (token GitHub đi qua
// env của process con, không qua argv/URL — xem GitTokenService.authEnv).
// Cùng kỹ thuật với git_process_env_test.dart: trỏ `executable` vào chương trình
// in env (`env` POSIX / `cmd /c set` Windows) rồi đọc stdout. Không mạng, token giả.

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

  test('caller variables reach the child process', () async {
    final out = await dump(environment: {'ODOO_AUTO_CFG_PROBE': 'probe-value'});
    expect(out, contains('ODOO_AUTO_CFG_PROBE=probe-value'));
  });

  test('GIT_TERMINAL_PROMPT=0 is kept when the caller adds other variables',
      () async {
    final out = await dump(environment: {'ODOO_AUTO_CFG_PROBE': '1'});
    expect(out, contains('GIT_TERMINAL_PROMPT=0'));
    expect(out.toLowerCase(), contains('path='),
        reason: 'parent env must still be inherited');
  });

  test('no environment argument: behaves as before (prompt off, no probe)',
      () async {
    final out = await dump();
    expect(out, contains('GIT_TERMINAL_PROMPT=0'));
    expect(out, isNot(contains('ODOO_AUTO_CFG_PROBE')));
  });

  test('a caller value for GIT_TERMINAL_PROMPT overrides the default',
      () async {
    final out = await dump(environment: {'GIT_TERMINAL_PROMPT': '1'});
    expect(out, contains('GIT_TERMINAL_PROMPT=1'));
    expect(out, isNot(contains('GIT_TERMINAL_PROMPT=0')));
  });

  test('authEnv variables reach the child; token not in plaintext', () async {
    const token = 'ghp_FAKEenvtoken0001';
    final out = await dump(environment: GitTokenService.authEnv(token));
    expect(out, contains('GIT_CONFIG_COUNT=1'));
    expect(out, contains('GIT_CONFIG_KEY_0=http.extraheader'));
    expect(out, contains('GIT_CONFIG_VALUE_0=Authorization: Basic '));
    expect(out, isNot(contains(token)));
    expect(out, contains('GIT_TERMINAL_PROMPT=0'));
  });
}
