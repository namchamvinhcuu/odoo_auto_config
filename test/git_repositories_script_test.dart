// Chạy `git-repositories.sh` mà app sinh ra, với `git` và `curl` giả; `jq` là thật. Regression
// test cho bug B-M11: script luôn thoát với 0 và nuốt lý do của git.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/templates/odoo_templates.dart';
import 'package:path/path.dart' as p;

import 'support/folders.dart';

String _repos(List<String> names) => [
      for (final name in names)
        '{"clone_url": "https://github.com/acme/$name.git"}',
    ].join(',');

void main() {
  late String temp;

  String read(String name) => File(p.join(temp, name)).readAsStringSync();

  setUp(() {
    final dir = Directory.systemTemp.createTempSync('git_repositories_');
    addTearDown(() => dir.deleteSync(recursive: true));
    temp = dir.resolveSymbolicLinksSync();
    fill(temp, {
      'home/.keep': '',
      'project/git-repositories.sh':
          OdooTemplates.gitRepositoriesSh(org: 'acme'),
      // Đã clone từ trước.
      'project/addons/old/a.py': '',
      'project/addons/pull-breaks/a.py': '',
      'git.log': '',
    });
    writeScript(p.join(temp, 'bin', 'git'), '''
echo "\$* (\${PWD##*/})" >> '$temp/git.log'
case "\$1 \${PWD##*/} \$2" in
  'pull pull-breaks '*)
    echo 'fatal: refusing to merge'
    echo "from 'https://x:fake-token@github.com/acme/a' and http://fake-token@host/b@2" >&2
    exit 1 ;;
  pull*) echo 'Updating 1..2' ;;
  clone*clone-breaks.git) echo 'fatal: repository not found' >&2; exit 128 ;;
  clone*) mkdir "\$(basename "\$2" .git)" ;;
esac''');
  });

  /// Chạy script. `curl` in [warning] ra stderr và trả lời [pages]; khi hết trang thì
  /// thoát với [code].
  Future<({int code, String output})> run(List<String> pages,
      {int code = 0, String warning = ''}) async {
    fill(temp, {
      for (final (i, page) in pages.indexed) 'page${i + 1}': page,
    });
    writeScript(p.join(temp, 'bin', 'curl'), '''
cat > '$temp/curl.stdin'
echo "\$*" >> '$temp/curl.log'
[ -z '$warning' ] || echo '$warning' >&2
page="$temp/page\${*##*&page=}"
[ ! -e "\$page" ] || { cat "\$page"; exit 0; }
exit $code''');
    final result = await Process.run(
      'bash',
      ['git-repositories.sh'],
      workingDirectory: p.join(temp, 'project'),
      environment: {
        'HOME': p.join(temp, 'home'),
        'GITHUB_TOKEN': 'fake-token',
        'PATH': '${p.join(temp, 'bin')}:${Platform.environment['PATH']}',
      },
    ).timeout(const Duration(seconds: 20));
    final output = '${result.stdout}${result.stderr}'
        .replaceAll(RegExp('\x1B\\[[0-9;]*m'), '');
    expect(output, isNot(contains('fake-token')));
    expect(read('curl.log'), isNot(contains('fake-token')));
    expect(read('curl.stdin'), contains('Authorization: token fake-token'));
    expect(output, contains('END OF SUMMARY'));
    return (code: result.exitCode, output: output);
  }

  // Một cảnh báo của curl không được lẫn vào câu trả lời.
  for (final warning in ['', 'Warning: something about a config file']) {
    test('everything works: exit code 0 (stderr of curl: "$warning")',
        () async {
      final result = await run([
        '[${_repos(['old', 'new'])}]',
        '[${_repos(['last'])}]',
        '[]',
      ], warning: warning);
      expect(result.code, 0, reason: result.output);
      expect(result.output, contains('INSTALL: new,last\n'));
      expect(result.output, contains('UPGRADE: old\n'));
      expect(result.output, contains('ERROR: None\n'));
      expect(read('git.log').trim().split('\n'), [
        'pull (old)',
        'clone https://github.com/acme/new.git (addons)',
        'clone https://github.com/acme/last.git (addons)',
      ]);
    });
  }

  test('an organization without repos is fine', () async {
    expect((await run(['[]'])).code, 0);
  });

  test('a failed pull: its output without a token, exit code 1, and the others '
      'are done', () async {
    final result = await run(['[${_repos(['pull-breaks', 'old', 'new'])}]', '[]']);
    expect(result.code, 1);
    expect(result.output, contains('Pull failed for pull-breaks'));
    expect(
        result.output,
        contains('fatal: refusing to merge\n'
            "from 'https://github.com/acme/a' and http://host/b@2\n"));
    expect(result.output, contains('ERROR: pull-breaks\n'));
    expect(result.output, contains('INSTALL: new\n'));
    expect(result.output, contains('UPGRADE: old\n'));
  });

  test('a failed clone: its output, exit code 1, and the others are done',
      () async {
    final result = await run(['[${_repos(['clone-breaks', 'old', 'new'])}]', '[]']);
    expect(result.code, 1);
    expect(result.output, contains('fatal: repository not found'));
    expect(result.output, contains('ERROR: clone-breaks\n'));
    expect(result.output, contains('INSTALL: new\n'));
    expect(result.output, contains('UPGRADE: old\n'));
  });

  test('curl fails: its reason, exit code 1', () async {
    final result =
        await run([], code: 6, warning: 'curl: (6) Could not resolve host');
    expect(result.code, 1);
    expect(result.output, contains('Cannot reach GitHub\n'));
    expect(result.output, contains('curl: (6) Could not resolve host\n'));
    expect(read('git.log'), isEmpty);
  });

  test('curl fails on the second page: exit code 1, the first page is done',
      () async {
    final result = await run(['[${_repos(['new'])}]'], code: 28);
    expect(result.code, 1);
    expect(result.output, contains('INSTALL: new\n'));
    expect(result.output, contains('Cannot reach GitHub\n'));
  });

  for (final (what, answer, reason) in [
    ('a refusal', '{"message": "Bad credentials"}', 'Bad credentials'),
    ('an object', '{"a": 1}', 'unexpected answer from GitHub'),
    ('a text in JSON', '"busy"', 'unexpected answer from GitHub'),
    ('HTML','<html>502</html>', 'unexpected answer from GitHub'),
    ('nothing', '', 'unexpected answer from GitHub'),
  ]) {
    test('GitHub answers with $what: exit code 1', () async {
      final result = await run([answer]);
      expect(result.code, 1);
      expect(result.output, contains('API Error: $reason\n'));
      expect(read('git.log'), isEmpty);
    });
  }
}
