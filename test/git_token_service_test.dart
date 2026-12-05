// Tests cho GitTokenService — token GitHub không còn nằm trong script
// git-repositories (script mới `source ~/.secrets/github.env`), nhưng script cũ
// (token literal) vẫn phải đọc được.
// Regression: literalScriptToken từng trả chuỗi `${GITHUB_TOKEN:-}` như thể đó
// là token thật khi gặp script mới.
//
// KHÔNG đụng ~/.secrets/github.env thật: mọi test dùng file trong temp dir.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/services/git_token_service.dart';
import 'package:odoo_auto_config/templates/odoo_templates.dart';

void main() {
  group('parseEnvToken', () {
    test('plain KEY=value', () {
      expect(GitTokenService.parseEnvToken('GITHUB_TOKEN=ghp_x'), 'ghp_x');
    });
    test('export prefix', () {
      expect(
          GitTokenService.parseEnvToken('export GITHUB_TOKEN=ghp_x'), 'ghp_x');
    });
    test('double quoted', () {
      expect(GitTokenService.parseEnvToken('GITHUB_TOKEN="ghp_x"'), 'ghp_x');
    });
    test('single quoted', () {
      expect(GitTokenService.parseEnvToken("GITHUB_TOKEN='ghp_x'"), 'ghp_x');
    });
    test('trailing comment, unquoted and quoted', () {
      expect(GitTokenService.parseEnvToken('GITHUB_TOKEN=ghp_x # my pat'),
          'ghp_x');
      expect(GitTokenService.parseEnvToken('GITHUB_TOKEN="ghp_x" # my pat'),
          'ghp_x');
    });
    test('spaces around =', () {
      expect(GitTokenService.parseEnvToken('GITHUB_TOKEN = ghp_x'), 'ghp_x');
    });
    test('CRLF line endings never leak \\r into the token', () {
      expect(GitTokenService.parseEnvToken('FOO=1\r\nGITHUB_TOKEN=ghp_x\r\n'),
          'ghp_x');
      expect(GitTokenService.parseEnvToken('GITHUB_TOKEN="ghp_x"\r\n'),
          'ghp_x');
    });
    test('found among other keys / comments', () {
      const env = '# secrets\nOTHER=1\n\nGITHUB_TOKEN=ghp_x\nMORE=2\n';
      expect(GitTokenService.parseEnvToken(env), 'ghp_x');
    });
    test('empty value / empty quotes -> null', () {
      expect(GitTokenService.parseEnvToken('GITHUB_TOKEN='), isNull);
      expect(GitTokenService.parseEnvToken('GITHUB_TOKEN=\n'), isNull);
      expect(GitTokenService.parseEnvToken('GITHUB_TOKEN=""'), isNull);
      expect(GitTokenService.parseEnvToken("GITHUB_TOKEN=''"), isNull);
    });
    test('empty value followed by another key must NOT swallow that key', () {
      // Bug (found by this test): `\s*` after `=` also eats the newline, so the
      // next line's text (`OTHER=y`) is returned as the token.
      expect(GitTokenService.parseEnvToken('GITHUB_TOKEN=\nOTHER=y'), isNull);
    });
    test('empty value followed by another key (CRLF) -> null', () {
      expect(GitTokenService.parseEnvToken('GITHUB_TOKEN=\r\nOTHER=y\r\n'),
          isNull);
    });
    test('empty value then a key of the real file shape -> null', () {
      expect(
          GitTokenService.parseEnvToken(
              'GITHUB_TOKEN=\nGITLAB_TOKEN=glpat_secret\n'),
          isNull);
    });
    test('duplicate GITHUB_TOKEN lines: the LAST wins (shell source semantics)',
        () {
      expect(
          GitTokenService.parseEnvToken(
              'GITHUB_TOKEN=ghp_FAKEold\nOTHER=1\nexport GITHUB_TOKEN="ghp_FAKEnew"\n'),
          'ghp_FAKEnew');
    });
    test('duplicate GITHUB_TOKEN lines: last one empty -> null', () {
      expect(
          GitTokenService.parseEnvToken(
              'GITHUB_TOKEN=ghp_FAKEold\nGITHUB_TOKEN=\n'),
          isNull);
      expect(
          GitTokenService.parseEnvToken(
              'GITHUB_TOKEN=ghp_FAKEold\nGITHUB_TOKEN=""\n'),
          isNull);
    });
    test('tab around = is accepted', () {
      expect(GitTokenService.parseEnvToken('GITHUB_TOKEN\t=\tghp_FAKE'),
          'ghp_FAKE');
    });
    test('absent / empty content -> null', () {
      expect(GitTokenService.parseEnvToken(''), isNull);
      expect(GitTokenService.parseEnvToken('# nothing here\n'), isNull);
    });
    test('other token-like keys do NOT match', () {
      expect(GitTokenService.parseEnvToken('OTHER_TOKEN=y'), isNull);
      expect(GitTokenService.parseEnvToken('MY_GITHUB_TOKEN=y'), isNull);
      expect(GitTokenService.parseEnvToken('GITHUB_TOKEN_2=y'), isNull);
      expect(GitTokenService.parseEnvToken('# GITHUB_TOKEN=y'), isNull);
    });
  });

  group('readEnvFileToken (temp dir only)', () {
    late Directory dir;
    setUp(() async {
      dir = await Directory.systemTemp.createTemp('git_token_svc_test_');
    });
    tearDown(() => dir.delete(recursive: true));

    test('missing file -> null', () async {
      expect(await GitTokenService.readEnvFileToken('${dir.path}/nope.env'),
          isNull);
    });
    test('file with token -> token', () async {
      final f = File('${dir.path}/github.env')
        ..writeAsStringSync('GITHUB_TOKEN=ghp_file\n');
      expect(await GitTokenService.readEnvFileToken(f.path), 'ghp_file');
    });
    test('file without GITHUB_TOKEN -> null', () async {
      final f = File('${dir.path}/github.env')
        ..writeAsStringSync('OTHER_TOKEN=y\n');
      expect(await GitTokenService.readEnvFileToken(f.path), isNull);
    });
    test('unreadable path (a directory) -> null, no throw', () async {
      expect(await GitTokenService.readEnvFileToken(dir.path), isNull);
    });
  });

  group('literalScriptToken', () {
    test('old sh script: TOKEN="ghp_abc"', () {
      const sh = '#!/bin/bash\nTOKEN="ghp_abc"\nORG_NAME="x"\n';
      expect(GitTokenService.literalScriptToken(sh), 'ghp_abc');
    });
    test(r'old ps1 script: $TOKEN = "ghp_abc"', () {
      const ps1 = '# cfg\n\$TOKEN = "ghp_abc"\n\$ORG_NAME = "x"\n';
      expect(GitTokenService.literalScriptToken(ps1), 'ghp_abc');
    });
    test(r'NEW generated sh script -> null (was: literal ${GITHUB_TOKEN:-})',
        () {
      final sh = OdooTemplates.gitRepositoriesSh(org: 'acme');
      expect(GitTokenService.literalScriptToken(sh), isNull);
    });
    test('NEW generated ps1 script -> null', () {
      final ps1 = OdooTemplates.gitRepositoriesPs1(org: 'acme');
      expect(GitTokenService.literalScriptToken(ps1), isNull);
    });
    test('placeholder YOUR_GITHUB_TOKEN -> null', () {
      expect(
          GitTokenService.literalScriptToken('TOKEN="YOUR_GITHUB_TOKEN"\n'),
          isNull);
      expect(
          GitTokenService.literalScriptToken(
              '\$TOKEN = "YOUR_GITHUB_TOKEN"\n'),
          isNull);
    });
    test('empty token / no TOKEN line -> null', () {
      expect(GitTokenService.literalScriptToken('TOKEN=""\n'), isNull);
      expect(GitTokenService.literalScriptToken('echo hi\n'), isNull);
    });
    test('any env reference form -> null', () {
      expect(GitTokenService.literalScriptToken('TOKEN="\$GITHUB_TOKEN"'),
          isNull);
      expect(GitTokenService.literalScriptToken('TOKEN="\${GITHUB_TOKEN}"'),
          isNull);
    });
  });

  group('authEnv', () {
    const token = 'ghp_FAKEtoken1234567890';

    test('shape: one http.extraheader config entry', () {
      final env = GitTokenService.authEnv(token);
      expect(env.keys.toSet(), {
        'GIT_CONFIG_COUNT',
        'GIT_CONFIG_KEY_0',
        'GIT_CONFIG_VALUE_0',
      });
      expect(env['GIT_CONFIG_COUNT'], '1');
      expect(env['GIT_CONFIG_KEY_0'], 'http.extraheader');
    });

    test('value decodes to exactly x-access-token:<token>', () {
      final value = GitTokenService.authEnv(token)['GIT_CONFIG_VALUE_0']!;
      expect(value, startsWith('Authorization: Basic '));
      final b64 = value.substring('Authorization: Basic '.length);
      expect(utf8.decode(base64Decode(b64)), 'x-access-token:$token');
    });

    test('token never appears in plaintext in any value', () {
      final env = GitTokenService.authEnv(token);
      for (final v in env.values) {
        expect(v, isNot(contains(token)));
      }
    });

    test('different tokens give different headers', () {
      expect(GitTokenService.authEnv('ghp_FAKEa')['GIT_CONFIG_VALUE_0'],
          isNot(GitTokenService.authEnv('ghp_FAKEb')['GIT_CONFIG_VALUE_0']));
    });
  });

  // TEXT CHECK (not behaviour): `_publish` in publish_modules_dialog.dart is a
  // private method of a widget needing real git + GitHub, so there is no cheap
  // seam. This only guards against the token creeping back into the remote URL
  // or the log.
  group('publish_modules_dialog source (text check, not behaviour)', () {
    late String src;
    setUpAll(() {
      src = File('lib/screens/odoo_workspace/publish_modules_dialog.dart')
          .readAsStringSync();
    });

    test('token is not embedded in a URL', () {
      expect(src, isNot(contains(r'$_gitToken@')));
      expect(src, isNot(contains(r'${_gitToken}@')));
    });
    test('no curl child process (token would be in argv); uses GitHubApi', () {
      expect(src, isNot(contains("Process.run('curl'")));
      expect(src, isNot(contains('Process.run("curl"')));
      expect(src, contains('GitHubApi.createOrgRepo('));
    });
    test('log lines do not print the raw command', () {
      expect(src, isNot(contains('cmd.join')));
    });
    test('push gets its auth through GitTokenService.authEnv', () {
      expect(src, contains('GitTokenService.authEnv(_gitToken)'));
      expect(src, contains("'remote', 'set-url', 'origin'"));
    });
  });

  group('resolveScriptToken', () {
    late Directory dir;
    late String envPath;
    setUp(() async {
      dir = await Directory.systemTemp.createTemp('git_token_svc_test_');
      envPath = '${dir.path}/github.env';
    });
    tearDown(() => dir.delete(recursive: true));

    test('literal token in script wins over env file', () async {
      File(envPath).writeAsStringSync('GITHUB_TOKEN=ghp_env\n');
      final t = await GitTokenService.resolveScriptToken('TOKEN="ghp_lit"\n',
          envFile: envPath);
      expect(t, 'ghp_lit');
    });
    test('new script -> token from env file', () async {
      File(envPath).writeAsStringSync('export GITHUB_TOKEN="ghp_env"\n');
      final t = await GitTokenService.resolveScriptToken(
          OdooTemplates.gitRepositoriesSh(org: 'acme'),
          envFile: envPath);
      expect(t, 'ghp_env');
    });
    test('placeholder script -> falls through to env file', () async {
      File(envPath).writeAsStringSync('GITHUB_TOKEN=ghp_env\n');
      final t = await GitTokenService.resolveScriptToken(
          'TOKEN="YOUR_GITHUB_TOKEN"\n',
          envFile: envPath);
      expect(t, 'ghp_env');
    });
    test('neither literal nor env file -> null', () async {
      final t = await GitTokenService.resolveScriptToken(
          OdooTemplates.gitRepositoriesSh(),
          envFile: '${dir.path}/missing.env');
      expect(t, isNull);
    });
    test('new script + env file lacking GITHUB_TOKEN -> null', () async {
      File(envPath).writeAsStringSync('OTHER_TOKEN=y\n');
      final t = await GitTokenService.resolveScriptToken(
          OdooTemplates.gitRepositoriesPs1(),
          envFile: envPath);
      expect(t, isNull);
    });
  });
}
