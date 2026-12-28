// Bản cũ của app ghi token vào URL của remote, và git nhắc lại URL đó trong vài thông báo:
// token không được ra tới màn hình.

import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/services/git_process.dart';

import 'support/git_remote.dart';
import 'support/git_repo.dart';

const _said = "fatal: unable to access 'https://me:fake-token@github.com/o/r.git/' "
    'and http://fake-token@localhost:3000/o/r';
const _shown = "fatal: unable to access 'https://github.com/o/r.git/' "
    'and http://localhost:3000/o/r';

void main() {
  for (final (text, shown) in [
    (_said, _shown),
    // Tên đăng nhập là một email.
    ('https://me@example.com:fake-token@github.com/o/r', 'https://github.com/o/r'),
    ('https://github.com/o/r@2', 'https://github.com/o/r@2'),
    ('To https://github.com/o/r by me@example.com',
      'To https://github.com/o/r by me@example.com'),
    ('git@github.com:o/r.git', 'git@github.com:o/r.git'),
    ('', ''),
  ]) {
    test('withoutUserInfo: "$text"',
        () => expect(withoutUserInfo(text), shown));
  }

  group('a pull that fails', () {
    late GitRepo repo;

    setUp(() async {
      repo = await GitRepo.create();
      repo.beforeGit('echo "$_said"; echo "$_said" >&2; exit 1');
    });

    test('followProcess', () async {
      final lines = <String>[];
      final pull = await startGit(['pull'], workingDir: repo.root);
      expect(await followProcess(pull, lines.add), 1);
      expect(lines, [_shown, _shown]);
    });

    // stdout của runGit là dữ liệu cho app, nên giữ nguyên.
    test('runGit', () async {
      final result = await runGit(['pull'], workingDir: repo.root);
      expect(result.exitCode, 1);
      expect(result.stderr, '$_shown\n');
      expect(result.stdout, '$_said\n');
    });
  });
}
