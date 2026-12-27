// Tạo, chuyển và publish nhánh trên repo thật: đúng nhánh, đúng điểm bắt đầu, và một
// lần bị từ chối không tạo ra gì.

import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/services/git_branch_service.dart';
import 'package:odoo_auto_config/services/git_service.dart';
import 'package:path/path.dart' as p;

import 'support/folders.dart';
import 'support/git_remote.dart';
import 'support/git_repo.dart';

/// Upstream của [branch], rỗng khi không có.
Future<String> _upstream(GitRepo repo, String branch) async => (await repo.run(
        ['for-each-ref', '--format=%(upstream)', 'refs/heads/$branch']))
    .trim();

/// Từ đây lệnh git của app khớp [args] (một mẫu `case` của sh) kết thúc bằng [exitCode].
void _failing(GitRepo repo, String args, int exitCode) =>
    GitService.debugOverrideCachedGitPath(writeScript(
        p.join(repo.temp, 'shim', 'git'),
        'case "\$*" in $args) echo "boom" >&2; exit $exitCode;; esac\n'
        "exec '${repo.git}' \"\$@\""));

void main() {
  group('createBranch', () {
    test('from HEAD', () async {
      final repo = await GitRemote.withBranches();
      repo.write('dirty', 'wip\n');
      expect(await GitBranchService.createBranch(repo.root, 'new'),
          (success: true, output: 'Created and switched to new'));
      expect(await repo.head(), 'refs/heads/new');
      expect(await repo.sha('new'), await repo.sha('main'));
      expect(repo.files()['dirty'], 'wip\n');
    });

    test('before the first commit', () async {
      final repo = await GitRepo.create();
      final result = await GitBranchService.createBranch(repo.root, 'new');
      expect(result.success, isTrue, reason: result.output);
      expect(await GitBranchService.headBranch(repo.root), 'new');
    });

    test('from a remote branch of another name does not follow it', () async {
      final repo = await GitRemote.withBranches();
      final result = await GitBranchService.createBranch(repo.root, 'new',
          baseBranch: 'refs/remotes/origin/dev');
      expect(result.success, isTrue, reason: result.output);
      expect(await repo.sha('new'), await repo.sha('dev'));
      expect(await _upstream(repo, 'new'), '');
    });

    test('from the remote branch of its own name follows it', () async {
      final repo = await GitRemote.withBranches();
      await repo.run(['branch', '-q', '-D', 'dev']);
      final result = await GitBranchService.createBranch(repo.root, 'dev',
          baseBranch: 'refs/remotes/origin/dev');
      expect(result.success, isTrue, reason: result.output);
      expect(await _upstream(repo, 'dev'), 'refs/remotes/origin/dev');
    });

    // Với cấu hình này git cho nhánh mới đi theo cả một nhánh local.
    test('branch.autoSetupMerge=always does not make it follow its base',
        () async {
      final repo = await GitRemote.withBranches();
      await repo.run(['config', 'branch.autoSetupMerge', 'always']);
      await GitBranchService.createBranch(repo.root, 'new',
          baseBranch: 'refs/heads/dev');
      expect(await repo.head(), 'refs/heads/new');
      expect(await _upstream(repo, 'new'), '');
    });

    test('a name that is taken is refused', () async {
      final repo = await GitRemote.withBranches();
      final before = await repo.everything();
      final result = await GitBranchService.createBranch(repo.root, 'dev');
      expect(result.success, isFalse);
      expect(result.output, contains('already exists'));
      expect(await repo.everything(), before);
    });
  });

  group('switchBranch', () {
    test('a file, a folder and a tag have the name of the branch', () async {
      final repo = await GitRemote.withBranches();
      await repo.commit({'dev': 'a file\n', 'work/x': 'a folder\n'});
      await repo.strayTag('dev');
      for (final branch in ['work', 'main', 'dev']) {
        final result = await GitBranchService.switchBranch(repo.root, branch);
        expect(result.success, isTrue, reason: result.output);
        expect(await repo.head(), 'refs/heads/$branch');
      }
    });

    test('to a branch that is only on origin, next to a file of its name',
        () async {
      final repo = await GitRemote.withBranches();
      await repo.run(['branch', '-q', '-D', 'dev']);
      repo.write('dev', 'a file\n');
      final result = await GitBranchService.switchBranch(repo.root, 'dev');
      expect(result.success, isTrue, reason: result.output);
      expect(await repo.head(), 'refs/heads/dev');
      expect(await _upstream(repo, 'dev'), 'refs/remotes/origin/dev');
    });
  });

  // Hai đường chuyển nhánh: dialog Git Branches và chuyển nhiều repo một lúc.
  <String, Future<GitResult> Function(String, String)>{
    'switchBranch': GitBranchService.switchBranch,
    'switchOrCreateBranch': GitBranchService.switchOrCreateBranch,
  }.forEach((name, change) {
    test('$name: only on origin, with a tag of its name: the branch from origin',
        () async {
      final repo = await GitRemote.withBranches();
      await repo.run(['branch', '-q', '-D', 'dev']);
      await repo.strayTag('dev');
      final result = await change(repo.root, 'dev');
      expect(await repo.head(), 'refs/heads/dev');
      expect(await repo.sha('refs/heads/dev'),
          await repo.sha('refs/remotes/origin/dev'));
      expect(await _upstream(repo, 'dev'), 'refs/remotes/origin/dev');
      expect(result.success, isTrue, reason: result.output);
    });
  });

  group('switchOrCreateBranch', () {
    test('switches to a branch that is here', () async {
      final repo = await GitRemote.withBranches();
      final before = await repo.refs();
      expect(await GitBranchService.switchOrCreateBranch(repo.root, 'dev'),
          (success: true, output: 'Switched to dev'));
      expect(await repo.head(), 'refs/heads/dev');
      expect(await repo.refs(), before);
    });

    test('takes the branch from origin, also when a fork has it too', () async {
      final repo = await GitRemote.withBranches();
      await repo.run(['branch', '-q', '-D', 'dev']);
      await repo.addRemote('fork');
      await repo.run(['push', '-q', 'fork', 'work:refs/heads/dev']);
      final result =
          await GitBranchService.switchOrCreateBranch(repo.root, 'dev');
      expect(result.success, isTrue, reason: result.output);
      expect(await repo.head(), 'refs/heads/dev');
      expect(await repo.sha('dev'), await repo.sha('origin/dev'));
      expect(await _upstream(repo, 'dev'), 'refs/remotes/origin/dev');
    });

    test('creates a branch that is nowhere from HEAD', () async {
      final repo = await GitRemote.withBranches();
      await repo.run(['checkout', '-q', 'work']);
      expect(await GitBranchService.switchOrCreateBranch(repo.root, 'new'),
          (success: true, output: 'Created and switched to new'));
      expect(await repo.head(), 'refs/heads/new');
      expect(await repo.sha('new'), await repo.sha('work'));
      expect(await _upstream(repo, 'new'), '');
    });

    test('creates nothing when git cannot say where the branch is', () async {
      final repo = await GitRemote.withBranches();
      final before = await repo.everything();
      _failing(repo, '*for-each-ref*refs/remotes/*', 129);
      final result =
          await GitBranchService.switchOrCreateBranch(repo.root, 'new');
      expect(await repo.everything(), before, reason: result.output);
      expect(result.success, isFalse);
    });

    for (final where in ['only here', 'only on origin', 'only on a fork']) {
      test('a file in the way, the branch is $where: nothing is created',
          () async {
        final repo = await GitRemote.withBranches();
        if (where == 'only on a fork') {
          await repo.addRemote('fork');
          await repo.run(['push', '-q', 'fork', 'dev']);
        }
        if (where != 'only on origin') {
          await repo.run(['push', '-q', 'origin', ':refs/heads/dev']);
        }
        if (where != 'only here') {
          await repo.run(['branch', '-q', '-D', 'dev']);
        }
        repo.write('dev.txt', 'mine\n');
        final before = await repo.everything();
        final result =
            await GitBranchService.switchOrCreateBranch(repo.root, 'dev');
        expect(await repo.everything(), before, reason: result.output);
        expect(result.success, isFalse);
        expect(result.output, contains('dev.txt'));
      });
    }
  });

  group('publish', () {
    test('a tag of the same name is not in the way', () async {
      final repo = await GitRemote.withBranches();
      for (final (branch, start) in [('new', 'dev'), ('other', 'work')]) {
        await repo.strayTag(branch);
        await repo.run(['branch', '-q', '--no-track', branch, start]);
      }
      // `new` là nhánh đang đứng, `other` thì không.
      await repo.run(['checkout', '-q', 'new', '--']);
      for (final branch in ['new', 'other']) {
        final result = await GitBranchService.publishBranch(repo.root, branch);
        expect(result.success, isTrue, reason: result.output);
        expect(await _upstream(repo, branch), 'refs/remotes/origin/$branch');
        expect((await repo.remoteRefs())['refs/heads/$branch'],
            await repo.sha('refs/heads/$branch'));
      }
      expect((await repo.remoteRefs()).keys,
          isNot(contains(startsWith('refs/tags/'))));
      expect(await repo.subject('refs/heads/new'), 'publish new branch: new');
      expect(await repo.sha('refs/heads/other'), await repo.sha('work'));
    });

    // Nhánh tạo từ `origin/main` bằng app cũ hay `git checkout -b` đi theo nó.
    for (final (setting, value) in [
      ('push.default', 'upstream'),
      ('remote.origin.push', 'refs/heads/feat*:refs/heads/main*'),
    ]) {
      test('$setting does not send the branch to main on origin', () async {
        final repo = await GitRemote.withBranches();
        await repo.run(['config', setting, value]);
        final main = await repo.sha('refs/heads/main');
        for (final branch in ['feat', 'feat2']) {
          await repo.run(['checkout', '-q', '-b', branch, 'origin/main']);
          await repo.commit({branch: '1\n'});
        }
        // `feat2` là nhánh đang đứng, `feat` thì không.
        for (final branch in ['feat', 'feat2']) {
          final result = await GitBranchService.publishBranch(repo.root, branch);
          expect(result.success, isTrue, reason: result.output);
          final origin = await repo.remoteRefs();
          expect(origin['refs/heads/main'], main);
          expect(origin['refs/heads/$branch'],
              await repo.sha('refs/heads/$branch'));
          expect(await _upstream(repo, branch), 'refs/remotes/origin/$branch');
        }
      });
    }

    test('is refused in the middle of a git am', () async {
      final repo = await GitRemote.withBranches();
      await leaveUnfinished(repo, 'a git am');
      final before = await repo.everything();
      final result = await GitBranchService.publishBranch(repo.root, 'work');
      expect(result.success, isFalse);
      expect(result.output, contains('git am'));
      expect(await repo.everything(), before);
    });

    for (final (command, args) in [
      ('rev-parse MERGE_HEAD', '*"--verify MERGE_HEAD"*'),
      ('rev-parse CHERRY_PICK_HEAD', '*"--verify CHERRY_PICK_HEAD"*'),
      ('rev-parse REVERT_HEAD', '*"--verify REVERT_HEAD"*'),
      ('diff --cached', '*"diff --cached"*'),
    ]) {
      test('is refused when git $command fails', () async {
        final repo = await GitRemote.withBranches();
        await repo.run(['checkout', '-q', '-b', 'new']);
        final before = await repo.everything();
        _failing(repo, args, 129);
        expect(await GitBranchService.publishBranch(repo.root, 'new'),
            (success: false, output: 'Refusing to publish: boom'));
        expect(await repo.everything(), before);
      });
    }
  });
}
