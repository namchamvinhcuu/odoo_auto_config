// `mergeIntoCurrent` và `mergeIntoTarget` trên repo thật. Regression test cho bug: merge
// và push vào nhánh khác với nhánh trên màn hình.

import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/services/git_branch_service.dart';

import 'support/git_remote.dart';
import 'support/git_repo.dart';

/// Hai hướng merge, đều từ màn hình đang hiện nhánh `work`.
final _merges = <String, Future<MergeResult> Function(GitRepo repo)>{
  'into the current branch': (repo) =>
      GitBranchService.mergeIntoCurrent(repo.root, 'dev', 'work'),
  'into another branch': (repo) =>
      GitBranchService.mergeIntoTarget(repo.root, 'work', 'dev'),
};

void main() {
  _merges.forEach((name, merge) {
    group('merge $name', () {
      Future<void> expectRefused(
          GitRepo repo, HeadProblemKind kind, String? actual) async {
        final before = await repo.everything();
        await expectLater(merge(repo),
            throwsHeadProblem(kind, expected: 'work', actual: actual));
        expect(await repo.everything(), before);
      }

      test('is refused when another branch is checked out', () async {
        final repo = await GitRemote.withBranches();
        await expectRefused(repo, HeadProblemKind.otherBranch, 'main');
      });

      test('is refused on a detached HEAD', () async {
        final repo = await GitRemote.withBranches();
        await repo.run(['checkout', '-q', '--detach', 'work']);
        await expectRefused(repo, HeadProblemKind.detached, '');
      });

      for (final what in unfinishedWork) {
        test('is refused in the middle of $what', () async {
          final repo = await GitRemote.withBranches();
          await leaveUnfinished(repo, what);
          await expectRefused(repo, HeadProblemKind.busy, null);
        });
      }
    });
  });

  group('merge into the current branch', () {
    test('merges, pushes and says so', () async {
      final repo = await GitRemote.withBranches();
      await repo.run(['checkout', '-q', 'work']);
      final [work, dev, main] = [
        for (final b in ['work', 'dev', 'main']) await repo.sha(b),
      ];
      expect(
          await GitBranchService.mergeIntoCurrent(repo.root, 'dev', 'work'), (
        success: true,
        output: 'Merged dev into work and pushed',
        currentBranch: 'work',
      ));
      expect(await repo.parents('work'), [work, dev]);
      expect(await repo.head(), 'refs/heads/work');
      expect(await repo.remoteRefs(), {
        'refs/heads/main': main,
        'refs/heads/dev': dev,
        'refs/heads/work': await repo.sha('work'),
      });
    });

    test('merges the branch, not the tag or the file of the same name',
        () async {
      final repo = await GitRemote.withBranches();
      await repo.strayTag('dev');
      repo.write('dev', 'a file\n');
      final dev = await repo.sha('refs/heads/dev');
      await repo.run(['checkout', '-q', 'work']);
      final result =
          await GitBranchService.mergeIntoCurrent(repo.root, 'dev', 'work');
      expect(result.success, isTrue, reason: result.output);
      expect((await repo.parents('refs/heads/work'))[1], dev);
    });

    test('a conflict stays for the user to solve', () async {
      final repo = await GitRemote.withBranches();
      await repo.run(['checkout', '-q', 'dev']);
      await repo.commit({'a': 'dev\n'});
      await repo.run(['checkout', '-q', 'work']);
      await repo.commit({'a': 'work\n'});
      final pushed = await repo.remoteRefs();
      final result =
          await GitBranchService.mergeIntoCurrent(repo.root, 'dev', 'work');
      expect(result.success, isFalse);
      expect(result.output, contains('CONFLICT'));
      expect(result.currentBranch, 'work');
      expect(await repo.run(['ls-files', '-u']), isNotEmpty);
      expect(await repo.remoteRefs(), pushed);
    });

    test('a push that fails is not a success', () async {
      final repo = await GitRemote.withBranches();
      await repo.run(['checkout', '-q', 'work']);
      await repo.commitOnRemote('work', {'b': '1\n'});
      final result =
          await GitBranchService.mergeIntoCurrent(repo.root, 'dev', 'work');
      expect(result.success, isFalse);
      expect(result.output,
          startsWith('Merged dev into work (push failed: '));
    });
  });

  // Git tự viết lời nhắn nào thì app viết đúng lời nhắn đó.
  for (final target in ['main', 'master', 'release/1']) {
    test('the merge message into $target is the one git writes', () async {
      final repo = await GitRemote.withBranches();
      await repo.run(['checkout', '-q', '-B', target, 'main']);
      await repo.commit({'t': target});
      await repo.run(['push', '-q', '-u', 'origin', target]);
      final base = await repo.sha(target);
      await repo.run(['merge', '-q', '--no-edit', 'dev']);
      final expected = await repo.subject('HEAD');
      expect(expected, startsWith("Merge branch 'dev'"));
      await repo.run(['reset', '-q', '--hard', base]);

      await GitBranchService.mergeIntoCurrent(repo.root, 'dev', target);
      expect(await repo.subject('HEAD'), expected);
      expect(await repo.parents('HEAD'), hasLength(2));
    });
  }

  group('merge into another branch', () {
    test('merges, pushes and comes back, with the unsaved work', () async {
      final repo = await GitRemote.withBranches();
      await repo.run(['checkout', '-q', 'work']);
      repo.write('dirty', 'wip\n');
      final [work, dev, main] = [
        for (final b in ['work', 'dev', 'main']) await repo.sha(b),
      ];
      final before = await repo.workState();
      expect(
          await GitBranchService.mergeIntoTarget(repo.root, 'work', 'dev'), (
        success: true,
        output: 'Merged work into dev and pushed',
        currentBranch: 'work',
      ));
      expect(await repo.workState(), before);
      expect(await repo.parents('dev'), [dev, work]);
      expect(await repo.subject('dev'), "Merge branch 'work' into dev");
      expect(await repo.remoteRefs(), {
        'refs/heads/main': main,
        'refs/heads/dev': await repo.sha('dev'),
        'refs/heads/work': work,
      });
    });

    test('tags, a file and a folder with the names of both branches', () async {
      final repo = await GitRemote.withBranches();
      await repo.strayTag('dev');
      await repo.strayTag('work');
      await repo.run(['checkout', '-q', 'work']);
      await repo.commit({'dev': 'a file\n', 'work/x': 'a folder\n'});
      final work = await repo.sha('refs/heads/work');
      final dev = await repo.sha('refs/heads/dev');
      final result =
          await GitBranchService.mergeIntoTarget(repo.root, 'work', 'dev');
      expect(result.success, isTrue, reason: result.output);
      expect(await repo.parents('refs/heads/dev'), [dev, work]);
      expect(await repo.head(), 'refs/heads/work');
      expect((await repo.remoteRefs())['refs/heads/dev'],
          await repo.sha('refs/heads/dev'));
    });

    test('unsaved work in the way of the switch: nothing happens', () async {
      final repo = await GitRemote.withBranches();
      await repo.run(['checkout', '-q', 'work']);
      repo.write('dev.txt', 'mine\n');
      final before = await repo.everything();
      final result =
          await GitBranchService.mergeIntoTarget(repo.root, 'work', 'dev');
      expect(result.success, isFalse);
      expect(result.output, startsWith('Checkout dev failed: '));
      expect(result.currentBranch, 'work');
      expect(await repo.everything(), before);
    });

    test('a conflict stays on the target, and nothing is pushed', () async {
      final repo = await GitRemote.withBranches();
      await repo.run(['checkout', '-q', 'dev']);
      await repo.commit({'a': 'dev\n'});
      await repo.run(['checkout', '-q', 'work']);
      await repo.commit({'a': 'work\n'});
      final pushed = await repo.remoteRefs();
      final result =
          await GitBranchService.mergeIntoTarget(repo.root, 'work', 'dev');
      expect(result.success, isFalse);
      expect(result.output, contains('CONFLICT'));
      expect(result.currentBranch, 'dev');
      expect(await repo.head(), 'refs/heads/dev');
      expect(await repo.remoteRefs(), pushed);
    });

    test('a conflict is reported with the branch it is on', () async {
      final repo = await GitRemote.withBranches();
      await repo.run(['checkout', '-q', 'dev']);
      await repo.commit({'a': 'dev\n'});
      await repo.run(['checkout', '-q', 'work']);
      await repo.commit({'a': 'work\n'});
      final result =
          await GitBranchService.mergeIntoTarget(repo.root, 'work', 'dev');
      expect(result.output, contains('CONFLICT'));
      expect(result.output, contains(RegExp(r'\bdev\b')));
    });

    // Merge đã xong, chỉ chưa commit: chuyển nhánh lúc này thì git bỏ merge đó.
    test('a hook that refuses the merge commit: stays on the target', () async {
      final repo = await GitRemote.withBranches();
      await repo.run(['checkout', '-q', 'work']);
      final [before, work] = [await repo.refs(), await repo.sha('work')];
      repo.hook('commit-msg', 'echo "bad message" >&2; exit 1');
      final result =
          await GitBranchService.mergeIntoTarget(repo.root, 'work', 'dev');
      expect(result.success, isFalse);
      expect(result.output, contains('bad message'));
      expect(result.currentBranch, 'dev');
      expect(await repo.head(), 'refs/heads/dev');
      expect(await repo.sha('MERGE_HEAD'), work);
      expect(await repo.refs(), before);
    });

    // Git từ chối trước khi merge, nên trên target không có gì để giải quyết.
    test('comes back when git does not even start the merge', () async {
      final repo = await GitRemote.withBranches();
      await repo.run(['checkout', '-q', 'work']);
      repo.write('staged', 'mine\n');
      await repo.run(['add', 'staged']);
      final before = await repo.everything();
      final result =
          await GitBranchService.mergeIntoTarget(repo.root, 'work', 'dev');
      expect(result.success, isFalse);
      expect(result.output, contains('staged'));
      expect(result.currentBranch, 'work');
      expect(await repo.everything(), before);
    });

    test('a push that fails still comes back, but is not a success', () async {
      final repo = await GitRemote.withBranches();
      await repo.run(['checkout', '-q', 'work']);
      await repo.commitOnRemote('dev', {'b': '1\n'});
      final result =
          await GitBranchService.mergeIntoTarget(repo.root, 'work', 'dev');
      expect(result.success, isFalse);
      expect(result.output, startsWith('Merged work into dev (push failed: '));
      expect(result.currentBranch, 'work');
      expect(await repo.head(), 'refs/heads/work');
    });

    test('says so when it cannot come back', () async {
      final repo = await GitRemote.withBranches();
      await repo.run(['checkout', '-q', 'work']);
      // Một chương trình khác giữ index ngay sau khi merge.
      repo.hook('post-merge', ': > .git/index.lock');
      final result =
          await GitBranchService.mergeIntoTarget(repo.root, 'work', 'dev');
      expect(await repo.head(), 'refs/heads/dev');
      expect(result.success, isFalse);
      expect(result.currentBranch, 'dev');
      expect(result.output, startsWith('Merged work into dev and pushed\n'));
      expect(result.output, contains('Still on dev, checkout work failed: '));
      expect(result.output, contains('index.lock'));
    });
  });
}
