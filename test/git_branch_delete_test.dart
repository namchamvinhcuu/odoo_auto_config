// `GitBranchService` xóa nhánh trên repo thật với remote thật.
// Regression test cho bug B-M3: xóa nhánh ở đây và trên origin làm mất commit không nhánh
// nào khác có, vì `git branch -d` hài lòng khi commit còn trên origin.

import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/services/git_branch_service.dart';

import 'support/git_remote.dart';
import 'support/git_repo.dart';

void main() {
  late GitRepo repo;

  Future<DeleteCheck> check([String branch = 'work', String? dir]) =>
      GitBranchService.checkDelete(dir ?? repo.root, branch);

  /// Số commit chỉ `work` có, với hai hash đúng là thứ đang có ở đây và trên origin.
  Future<int> onlyCopies() async {
    final result = await check();
    expect(result.error, isNull);
    expect(result.localSha, await repo.sha('refs/heads/work'));
    expect(result.remoteSha, (await repo.remoteRefs())['refs/heads/work']);
    return result.onlyCopies;
  }

  /// `work` có thêm một commit chưa push.
  Future<void> commitOnWork() async {
    await repo.run(['checkout', '-q', 'work']);
    await repo.commit({'local': '1\n'});
    await repo.run(['checkout', '-q', 'main']);
  }

  setUp(() async => repo = await GitRemote.withBranches());

  group('checkDelete counts', () {
    test('the commits here and on origin that nothing else has', () async {
      expect(await onlyCopies(), 1);
      await commitOnWork();
      expect(await onlyCopies(), 2);
    });

    test('what somebody else pushed since the last fetch', () async {
      await commitOnWork();
      final pushed = await repo.commitOnRemote('work', {'theirs': '1\n'});
      expect(await onlyCopies(), 3);
      expect((await check()).remoteSha, pushed);
    });

    test('the same when origin/HEAD is that branch', () async {
      await repo.run(['remote', 'set-head', 'origin', 'work']);
      expect(await repo.refs(), contains('refs/remotes/origin/HEAD'));
      expect(await onlyCopies(), 1);
    });

    test('the same when origin/HEAD points at a branch that is gone', () async {
      await repo.run([
        'symbolic-ref', 'refs/remotes/origin/HEAD', //
        'refs/remotes/origin/gone',
      ]);
      expect(await onlyCopies(), 1);
    });

    test('the same when a tag on another commit has that name', () async {
      await repo.strayTag('work');
      expect(await onlyCopies(), 1);
    });

    for (final (what, args, count) in [
      ('a depth-1 clone', ['--depth', '1'], 3),
      ('a single-branch clone', ['--single-branch', '--branch', 'main'], 3),
    ]) {
      test('in $what', () async {
        await repo.run(['checkout', '-q', '-B', 'main', 'main']);
        await repo.commit({'a': '2\n'});
        await repo.run(['push', '-q', 'origin', 'main']);
        final clone = await repo.cloneOrigin(args);
        await repo.run(['checkout', '-q', '-b', 'mine'], dir: clone);
        await repo.commit({'x': '1\n'}, dir: clone);
        await repo.commit({'x': '2\n'}, dir: clone);
        await repo.run(['push', '-q', '-u', 'origin', 'mine'], dir: clone);
        // Ở đây git không tự có origin/mine.
        expect(await repo.refs(dir: clone),
            isNot(contains('refs/remotes/origin/mine')));
        final pushed = await repo.commitOnRemote('mine', {'theirs': '1\n'});

        final result = await check('mine', clone);
        expect(result.error, isNull);
        expect(result.onlyCopies, count);
        expect(result.localSha, await repo.sha('refs/heads/mine', dir: clone));
        expect(result.remoteSha, pushed);
        // Một clone nông không tải lịch sử hay nhánh nào khác về.
        if (args.contains('--depth')) {
          expect((await repo.refs(dir: clone)).keys,
              isNot(contains(endsWith('/dev'))));
          expect(
              (await repo.run(['rev-list', '--count', 'origin/main'], dir: clone))
                  .trim(),
              '1');
        }
      });
    }

    test('the commits of leads/mine next to a published mine', () async {
      // Refspec của `mine` cũng khớp `leads/mine`, và cất nó thêm một lần ở
      // refs/remotes/eads/lorigin/mine. Đó không phải là một bản khác.
      final clone = await repo.cloneOrigin(['--depth', '1']);
      for (final branch in ['mine', 'leads/mine']) {
        await repo.run(['checkout', '-q', '-b', branch], dir: clone);
        await repo.commit({branch: '1\n'}, dir: clone);
        // Không qua `publishBranch`: nó thêm một commit của nó.
        await repo.run(['push', '-q', '-u', 'origin', branch], dir: clone);
        await GitBranchService.rememberPublished(clone, branch);
      }
      await repo.run(['checkout', '-q', 'main'], dir: clone);
      final result = await check('leads/mine', clone);
      expect(result.error, isNull);
      expect(result.onlyCopies, 1);
    });

    test('commits whose other copy is only remembered from before', () async {
      // `old` cũng có commit của work, nhưng ai đó đã xóa nó trên origin.
      await repo.run(['push', '-q', 'origin', 'work:refs/heads/old']);
      await repo.dropOnRemote('old');
      expect(await repo.refs(), contains('refs/remotes/origin/old'));
      expect(await onlyCopies(), 1);
    });
  });

  group('checkDelete does not count commits that are also on', () {
    for (final (what, args) in [
      ('another branch here', ['branch', 'copy', 'work']),
      ('another branch on origin', ['push', '-q', 'origin', 'work:refs/heads/copy']),
      // Chỉ refs/remotes/eads/ là bản cất thêm, không phải mọi tên có `eads/`.
      ('leads/copy on origin', ['push', '-q', 'origin', 'work:refs/heads/leads/copy']),
      ('a tag', ['tag', 'v1', 'work']),
      ('a tag with the name of the branch', ['tag', 'work', 'work']),
      ('the branch that is checked out', ['merge', '-q', 'work']),
    ]) {
      test(what, () async {
        await repo.run(args);
        expect(await onlyCopies(), 0);
      });
    }

    test('another branch in the same folder of names', () async {
      await repo.run(['branch', 'feature/a', 'work']);
      await repo.run(['branch', 'feature/b', 'work']);
      await repo.run(['push', '-q', 'origin', 'feature/a', 'feature/b']);
      await repo.run(['branch', '-q', '-D', 'work']);
      await repo.run(['push', '-q', 'origin', ':work']);
      expect((await check('feature/a')).onlyCopies, 0);
    });
  });

  group('checkDelete does not know when', () {
    test('origin cannot be reached', () async {
      repo.offline();
      final result = await check();
      expect(result.error, contains('does not appear to be a git repository'));
      // Vẫn cho biết đã đếm gì, để lúc xóa còn so lại được.
      expect(result.localSha, await repo.sha('work'));
      expect(result.remoteSha, await repo.sha('origin/work'));
    });

    test('the branch is gone on origin', () async {
      await repo.dropOnRemote('work');
      expect((await check()).error, contains("couldn't find remote ref"));
    });

    test('the other branches of origin cannot be fetched', () async {
      // Chính `work` thì vẫn fetch được, nên chỉ nhìn nó thì tưởng là đã biết.
      await repo.run([
        'config', '--add', 'remote.origin.fetch', //
        '+refs/heads/dev:refs/remotes/origin/main',
      ]);
      final result = await check();
      expect(result.error, contains('Cannot fetch both'));
      expect(result.localSha, await repo.sha('refs/heads/work'));
      expect(result.remoteSha, await repo.sha('origin/work'));
    });

    test('there is no such branch here', () async {
      await repo.commitOnRemote('theirs', {'theirs': '1\n'});
      final result = await check('theirs');
      expect(result.error, 'theirs cannot be read');
      expect(result.localSha, isNull);
    });

    test('git cannot count', () async {
      repo.breakGit('rev-list', reason: 'fatal: bad object');
      expect((await check()).error, 'fatal: bad object');
    });
  });

  group('deleteBranch', () {
    test('deletes while the branch is on the expected commit', () async {
      final result = await GitBranchService.deleteBranch(repo.root, 'work',
          force: true, expected: await repo.sha('work'));
      expect(result, (success: true, output: 'Force deleted branch work'));
      expect(await repo.refs(), isNot(contains('refs/heads/work')));
    });

    test('deletes nothing when the branch has moved', () async {
      final before = await repo.sha('work');
      await commitOnWork();
      // Tag ở commit đã đếm: nó không phải là nhánh.
      await repo.run(['tag', 'work', before]);
      final all = await repo.everything();
      final result = await GitBranchService.deleteBranch(repo.root, 'work',
          force: true, expected: before);
      expect(result.success, isFalse);
      expect(result.output, 'work has changed since it was checked');
      expect(await repo.everything(), all);
    });

    test('refuses an unmerged branch without force', () async {
      await commitOnWork();
      final all = await repo.everything();
      final result = await GitBranchService.deleteBranch(repo.root, 'work');
      expect(result.success, isFalse);
      expect(GitBranchService.isNotFullyMergedError(result.output), isTrue);
      expect(await repo.everything(), all);
    });
  });

  group('deleteRemoteBranch', () {
    test('keeps what somebody pushed after the check', () async {
      final checked = await check();
      final pushed = await repo.commitOnRemote('work', {'theirs': '1\n'});
      final result = await GitBranchService.deleteRemoteBranch(repo.root, 'work',
          expected: checked.remoteSha);
      expect(result.success, isFalse);
      expect(result.output, contains('stale info'));
      expect((await repo.remoteRefs())['refs/heads/work'], pushed);
    });

    test('also when a fetch in the background has already seen it', () async {
      // Lease không có hash sẽ so với origin/work, và origin/work vừa được cập nhật.
      final checked = await check();
      final pushed = await repo.commitOnRemote('work', {'theirs': '1\n'});
      await repo.run(['fetch', '-q', 'origin']);
      final result = await GitBranchService.deleteRemoteBranch(repo.root, 'work',
          expected: checked.remoteSha);
      expect(result.success, isFalse);
      expect((await repo.remoteRefs())['refs/heads/work'], pushed);
    });

    test('deletes only the branch when a tag has the same name', () async {
      await repo.run(['tag', 'work', 'main']);
      await repo.run(['push', '-q', 'origin', 'refs/tags/work']);
      final before = await repo.remoteRefs();
      final result = await GitBranchService.deleteRemoteBranch(
          repo.root, 'work',
          expected: before['refs/heads/work']);
      expect(result, (success: true, output: 'Deleted remote branch work'));
      expect(await repo.remoteRefs(), before..remove('refs/heads/work'));
    });

    test('deletes nothing when nobody knows what is there', () async {
      final before = await repo.everything();
      final result = await GitBranchService.deleteRemoteBranch(
          repo.root, 'work',
          expected: null);
      expect(result.success, isFalse);
      expect(result.output, 'the commit of work there is unknown');
      expect(await repo.everything(), before);
    });

    test('does not stop any later fetch of a shallow clone', () async {
      // Tên có ký tự của regexp, cạnh những tên mà regexp đó cũng khớp.
      const name = 'fix/a.b+c';
      String only(String branch) =>
          '+refs/heads/$branch:refs/remotes/origin/$branch';
      final names = [name, 'fix/aXb+c', 'fix/a.b+c2', 'fix/a.bbc'];
      for (final branch in names) {
        await repo.run(['push', '-q', 'origin', 'work:refs/heads/$branch']);
      }
      final clone = await repo.cloneOrigin(['--depth', '1']);
      for (final branch in names) {
        await repo.run(
            ['config', '--add', 'remote.origin.fetch', only(branch)],
            dir: clone);
      }
      expect(await GitBranchService.fetchAllBranches(clone), isNull);
      final result = await GitBranchService.deleteRemoteBranch(clone, name,
          expected: await repo.sha('origin/$name', dir: clone));
      expect(result.success, isTrue);
      final pushed = {
        for (final branch in names.skip(1))
          'refs/remotes/origin/$branch':
              await repo.commitOnRemote(branch, {'theirs': '1\n'}),
      };
      await repo.run(['fetch', '-q', 'origin'], dir: clone);
      final refs = await repo.refs(dir: clone);
      expect({for (final ref in pushed.keys) ref: refs[ref]}, pushed);
      expect(refs, isNot(contains('refs/remotes/origin/$name')));
    });

    test('says why it failed', () async {
      repo.offline();
      final result =
          await GitBranchService.deleteRemoteBranch(repo.root, 'work',
              expected: await repo.sha('origin/work'));
      expect(result.success, isFalse);
      expect(
          result.output, contains('does not appear to be a git repository'));
    });
  });
}
