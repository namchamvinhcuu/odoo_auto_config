// `GitBranchService.rememberPublished` với từng kiểu refspec: git ở đây phải biết nhánh vừa
// push, và mọi lần fetch sau đó vẫn chạy được, cả khi nhánh ấy mất trên origin. Cả đường đi
// từ lúc publish thì ở `git_branch_published_test.dart`.

import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/services/git_branch_service.dart';

import 'support/git_remote.dart';
import 'support/git_repo.dart';

const _all = '+refs/heads/*:refs/remotes/origin/*';
const _onlyMain = '+refs/heads/main:refs/remotes/origin/main';
const _onlyWork = '+refs/heads/work:refs/remotes/origin/work';

void main() {
  late GitRepo repo;

  /// Nhánh [branch] vừa được push, nhưng git ở đây không biết.
  Future<void> pushed(String branch, List<String> refspecs) async {
    repo = await GitRemote.withBranches();
    await repo.run(['push', '-q', 'origin', 'work:refs/heads/$branch']);
    if (branch != 'work') await repo.run(['branch', '-q', branch, 'work']);
    // Tag này không phải là nhánh, ở đây và trên origin.
    await repo.strayTag(branch);
    await repo.run(['push', '-q', 'origin', 'refs/tags/$branch']);
    await repo.run(['config', '--unset-all', 'remote.origin.fetch']);
    for (final refspec in refspecs) {
      await repo.run(['config', '--add', 'remote.origin.fetch', refspec]);
    }
    await repo.run(['update-ref', '-d', 'refs/remotes/origin/$branch']);
  }

  Future<List<String>> refspecs() async =>
      (await repo.run(['config', '--get-all', 'remote.origin.fetch']))
          .trim()
          .split('\n');

  for (final (branch, before) in [
    ('work', [_all]),
    ('work', [_onlyMain, _onlyWork]),
    // Git ở đây biết nhánh này, dưới một tên khác.
    ('work', [_onlyMain, '+refs/heads/work:refs/remotes/origin/w']),
    ('work', [_all, '^refs/heads/work']),
    ('ab/x', ['+refs/heads/ab/*:refs/remotes/origin/ab/*']),
    ('x-qa', ['+refs/heads/*-qa:refs/remotes/origin/*-qa']),
    // Thêm nữa thì hai nhánh có cùng một đích, và git từ chối mọi lần fetch.
    ('work', ['+refs/heads/main:refs/remotes/origin/work']),
  ]) {
    test('$branch with $before: nothing to add', () async {
      await pushed(branch, before);
      await GitBranchService.rememberPublished(repo.root, branch);
      expect(await refspecs(), before);
      await repo.run(['fetch', '-q', 'origin']);
      expect(await GitBranchService.fetchAllBranches(repo.root), isNull);
    });
  }

  for (final (branch, before) in [
    ('work', [_onlyMain]),
    ('work', [_onlyMain, '^refs/heads/dev']),
    ('work', ['+refs/heads/ab/*:refs/remotes/origin/ab/*']),
    ('work', ['+refs/heads/*-qa:refs/remotes/origin/*-qa']),
    // Đầu và cuối đều khớp, nhưng chồng lên nhau.
    ('aba', ['+refs/heads/ab*ba:refs/remotes/origin/ab*ba']),
  ]) {
    test('$branch with $before: git follows it from now on', () async {
      await pushed(branch, before);
      final onOrigin = 'refs/remotes/origin/$branch';
      await GitBranchService.rememberPublished(repo.root, branch);
      expect((await repo.refs())[onOrigin], await repo.sha('refs/heads/work'));
      final after = await refspecs();
      expect(after.take(before.length), before);
      await GitBranchService.rememberPublished(repo.root, branch);
      expect(await refspecs(), after);

      final theirs = await repo.commitOnRemote(branch, {'theirs': '1\n'});
      await repo.run(['fetch', '-q', 'origin']);
      expect((await repo.refs())[onOrigin], theirs);

      await repo.dropOnRemote(branch);
      await repo.run(['fetch', '-q', '--prune', 'origin']);
      expect(await repo.refs(), isNot(contains(onOrigin)));
    });
  }

  test('an entry that stores nothing does not count', () async {
    await pushed('work', [_onlyMain, 'refs/heads/work']);
    await GitBranchService.rememberPublished(repo.root, 'work');
    expect((await repo.refs())['refs/remotes/origin/work'],
        await repo.sha('refs/heads/work'));
    final theirs = await repo.commitOnRemote('work', {'theirs': '1\n'});
    await repo.run(['fetch', '-q', 'origin']);
    expect((await repo.refs())['refs/remotes/origin/work'], theirs);
  });

  test('is stored in a form that git accepts when the branch is gone',
      () async {
    await pushed('work', [_onlyMain]);
    await GitBranchService.rememberPublished(repo.root, 'work');
    expect(await refspecs(),
        [_onlyMain, '+refs/h*eads/work:refs/remotes/*origin/work']);
  });
}
