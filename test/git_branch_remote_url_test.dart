// Địa chỉ mà nút "mở trên web" đưa cho trình duyệt. Bản cũ của app ghi token vào URL của
// remote, và token đó không được ra tới trình duyệt.

import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/services/git_branch_service.dart';

import 'support/git_repo.dart';

void main() {
  for (final (remote, url) in [
    ('https://fake-token@github.com/o/r.git', 'https://github.com/o/r'),
    ('https://me:fake-token@github.com/o/r.git', 'https://github.com/o/r'),
    (
      'https://me@example.com:fake-token@github.com/o/r.git',
      'https://github.com/o/r',
    ),
    ('http://me:fake-token@localhost:3000/o/r', 'http://localhost:3000/o/r'),
    ('https://github.com/o/r.git', 'https://github.com/o/r'),
    ('https://github.com/o/r@2', 'https://github.com/o/r@2'),
    ('git@github.com:o/r.git', 'https://github.com/o/r'),
    ('ssh://git@github.com/o/r.git', 'ssh://git@github.com/o/r'),
  ]) {
    test('$remote: $url', () async {
      final repo = await GitRepo.create();
      await repo.run(['remote', 'add', 'origin', remote]);
      expect(await GitBranchService.getRemoteUrl(repo.root), url);
    });
  }
}
