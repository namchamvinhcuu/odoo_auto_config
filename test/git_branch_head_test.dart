// HEAD đang ở nhánh nào: `headBranch`, `requireHead` và danh sách nhánh, trên repo thật.
// Regression test cho bug: app làm việc trên nhánh nó nhớ, không phải nhánh đang đứng.

import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/services/git_branch_service.dart';
import 'package:odoo_auto_config/services/git_pull_rebase_service.dart';

import 'support/git_remote.dart';
import 'support/git_repo.dart';

void main() {
  group('headBranch', () {
    test('is the full name of the branch, also with slashes', () async {
      final repo = await GitRepo.create(committed: {'a': '1'});
      await repo.run(['checkout', '-q', '-b', 'feature/a&b']);
      expect(await GitBranchService.headBranch(repo.root), 'feature/a&b');
    });

    test('is the branch when a tag has the same name', () async {
      final repo = await GitRepo.create(committed: {'a': '1'});
      await repo.strayTag('main');
      expect(await GitBranchService.headBranch(repo.root), 'main');
    });

    test('is a branch that is really called heads/x', () async {
      final repo = await GitRepo.create(committed: {'a': '1'});
      await repo.run(['checkout', '-q', '-b', 'heads/x']);
      expect(await GitBranchService.headBranch(repo.root), 'heads/x');
      expect((await GitBranchService.loadLocalStatus(repo.root)).branch,
          'heads/x');
    });

    test('is known before the first commit', () async {
      final repo = await GitRepo.create();
      expect(await GitBranchService.headBranch(repo.root), 'main');
    });

    test('is null on a detached HEAD and outside a repo', () async {
      final repo = await GitRepo.create(committed: {'a': '1'});
      await repo.run(['checkout', '-q', '--detach']);
      expect(await GitBranchService.headBranch(repo.root), isNull);
      expect(await GitBranchService.headBranch(repo.temp), isNull);
    });
  });

  group('requireHead', () {
    test('passes on the branch, before the first commit too', () async {
      final repo = await GitRepo.create();
      await GitBranchService.requireHead(repo.root, 'main', idle: true);
      await repo.commit({'a': '1'});
      await repo.strayTag('main');
      await GitBranchService.requireHead(repo.root, 'main', idle: true);
    });

    test('names both branches when another one is checked out', () async {
      final repo = await GitRemote.withBranches();
      await expectLater(
          GitBranchService.requireHead(repo.root, 'dev'),
          throwsHeadProblem(HeadProblemKind.otherBranch,
              expected: 'dev', actual: 'main'));
    });

    test('refuses a detached HEAD, even when the branch is there', () async {
      final repo = await GitRemote.withBranches();
      await repo.run(['checkout', '-q', '--detach']);
      for (final shown in ['main', 'HEAD', '']) {
        await expectLater(GitBranchService.requireHead(repo.root, shown),
            throwsHeadProblem(HeadProblemKind.detached, expected: shown));
      }
    });

    for (final what in unfinishedWork) {
      test('in the middle of $what: busy only when it must be idle', () async {
        final repo = await GitRemote.withBranches();
        await leaveUnfinished(repo, what);
        await expectLater(
            GitBranchService.requireHead(repo.root, 'work', idle: true),
            throwsHeadProblem(HeadProblemKind.busy, expected: 'work'));
        if (what == 'a rebase') {
          await expectLater(GitBranchService.requireHead(repo.root, 'work'),
              throwsHeadProblem(HeadProblemKind.detached, expected: 'work'));
        } else {
          await GitBranchService.requireHead(repo.root, 'work');
        }
      });
    }
  });

  group('pull --rebase', () {
    for (final what in unfinishedWork) {
      test('in the middle of $what is refused', () async {
        final repo = await GitRemote.withBranches();
        await leaveUnfinished(repo, what);
        await repo.commitOnRemote('work', {'b': '1\n'});
        final before = await repo.everything();
        expect(await GitPullRebaseService.isBusy(repo.root), isTrue);
        final log = <String>[];
        final result = await GitPullRebaseService.pullRebase(repo.root,
            onOutput: log.add);
        expect(result.outcome, PullRebaseOutcome.refused);
        expect(log, isEmpty);
        expect(await repo.everything(), before);
      });
    }

    test('unsaved work alone does not make a repo busy', () async {
      final repo = await GitRemote.withBranches();
      repo.write('a', 'staged\n');
      await repo.run(['add', 'a']);
      repo.write('dirty', 'wip\n');
      expect(await GitPullRebaseService.isBusy(repo.root), isFalse);
    });
  });

  group('the branch on screen', () {
    test('has no heads/ in front when a tag has the same name', () async {
      final repo = await GitRemote.withBranches();
      await repo.strayTag('main');
      expect(
          (await GitBranchService.loadLocalStatus(repo.root)).branch, 'main');
      final branches = await GitBranchService.loadBranches(repo.root);
      expect(branches.current, 'main');
      expect(branches.local, contains(branches.current));
    });

    test('a branch with HEAD in its name is listed, origin/HEAD is not',
        () async {
      final repo = await GitRemote.withBranches();
      await repo.run(['branch', 'fix/HEADER']);
      await repo.run(['branch', 'x/HEAD']);
      await repo.run(['push', '-q', 'origin', 'fix/HEADER', 'x/HEAD']);
      await repo.run(['remote', 'set-head', 'origin', 'main']);
      final branches = await GitBranchService.loadBranches(repo.root);
      final all = ['dev', 'fix/HEADER', 'main', 'work', 'x/HEAD'];
      expect(branches.local, unorderedEquals(all));
      expect(branches.remote, unorderedEquals(all));
    });
  });
}
