// `fastForwardBranch`: pull một nhánh không đang đứng, mà không đụng tới thư mục làm việc.
// Regression test cho bug: stash, checkout, pull, checkout về, `stash pop` làm mất hoặc
// trộn lẫn thay đổi chưa commit.

import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/services/git_branch_service.dart';
import 'package:path/path.dart' as p;

import 'support/git_remote.dart';
import 'support/git_repo.dart';

/// Pull `dev` trong khi người dùng có đủ loại việc dở dang; không gì trong đó được đổi.
Future<({int exitCode, String log})> _pull(GitRepo repo,
    {String branch = 'dev'}) async {
  final before = await repo.workState();
  final log = <String>[];
  final exitCode = await GitBranchService.fastForwardBranch(repo.root, branch,
      onOutput: log.add);
  expect(await repo.workState(), before);
  return (exitCode: exitCode, log: log.join('\n'));
}

/// Một stash cũ, một file đã stage rồi sửa tiếp, một file chưa stage, một file mới.
Future<void> _unsavedWork(GitRepo repo) async {
  repo.write('a', 'old stash\n');
  await repo.run(['stash', 'push', '-q', '-m', 'an old stash']);
  repo.write('a', 'staged\n');
  await repo.run(['add', 'a']);
  repo.write('a', 'staged, then edited\n');
  repo.write('dirty', 'edited\n');
  repo.write('new', 'untracked\n');
}

void main() {
  late GitRepo repo;

  setUp(() async {
    repo = await GitRemote.withBranches();
    await _unsavedWork(repo);
  });

  /// Pull bị từ chối, và không ref nào của người dùng được đổi.
  Future<String> expectRefused({String branch = 'dev'}) async {
    Future<Map<String, String>> own() async =>
        (await repo.refs())..removeWhere((r, _) => r.startsWith('refs/remotes/'));
    final before = await own();
    final result = await _pull(repo, branch: branch);
    expect(result.exitCode, isNot(0));
    expect(await own(), before);
    return result.log;
  }

  test('moves the branch, and nothing else', () async {
    final before = await repo.refs();
    // Cùng file với một thay đổi chưa commit.
    final latest = await repo.commitOnRemote('dev', {'a': 'theirs\n'});
    final result = await _pull(repo);
    expect(result.exitCode, 0, reason: result.log);
    expect(result.log, contains('dev'));
    expect(await repo.refs(), {
      ...before,
      'refs/heads/dev': latest,
      'refs/remotes/origin/dev': latest,
    });
  });

  test('has nothing to do when it is up to date', () async {
    final before = await repo.refs();
    expect((await _pull(repo)).exitCode, 0);
    expect(await repo.refs(), before);
  });

  test('a tag of the same name, here and on origin, changes nothing', () async {
    final tag = await repo.strayTag('dev');
    await repo.run(['push', '-q', 'origin', 'refs/tags/dev']);
    final latest = await repo.commitOnRemote('dev', {'b': '1\n'});
    expect((await _pull(repo)).exitCode, 0);
    expect(await repo.sha('refs/heads/dev'), latest);
    expect(await repo.sha('refs/tags/dev'), tag);
  });

  test('refuses a branch that has diverged', () async {
    await repo.run(['branch', '-f', 'dev', 'work']);
    await repo.commitOnRemote('dev', {'b': '1\n'});
    expect(await expectRefused(), contains('non-fast-forward'));
  });

  test('has nothing to do for a branch with only new local commits', () async {
    final tree = (await repo.run(['rev-parse', 'dev^{tree}'])).trim();
    final own =
        (await repo.run(['commit-tree', '-p', 'dev', '-m', 'own', tree])).trim();
    await repo.run(['update-ref', 'refs/heads/dev', own]);
    final before = await repo.refs();
    final result = await _pull(repo);
    expect(await repo.refs(), before);
    expect(result.exitCode, 0, reason: result.log);
  });

  test('refuses the branch that is checked out', () async {
    await repo.commitOnRemote('main', {'b': '1\n'});
    expect(await expectRefused(branch: 'main'), contains('refusing to fetch'));
  });

  test('refuses a branch that is checked out in another worktree', () async {
    final other = p.join(repo.temp, 'worktree');
    await repo.run(['worktree', 'add', '-q', other, 'dev']);
    await repo.commitOnRemote('dev', {'b': '1\n'});
    expect(await expectRefused(), contains('refusing to fetch'));
    expect(await repo.run(['status', '--porcelain'], dir: other), isEmpty);
  });

  test('follows an upstream with another name', () async {
    final latest = await repo.commitOnRemote('release/2', {'b': '1\n'});
    await repo.run(['fetch', '-q']);
    await repo.run(['branch', '-q', '-f', '--no-track', 'dev', 'main']);
    await repo.run(['branch', '-q', '-u', 'origin/release/2', 'dev']);
    expect((await _pull(repo)).exitCode, 0);
    expect(await repo.sha('dev'), latest);
  });

  test('follows an upstream on another remote', () async {
    await repo.addRemote('fork');
    await repo.run(['push', '-q', 'fork', 'main', 'dev']);
    await repo.run(['branch', '-q', '-u', 'fork/dev', 'dev']);
    await repo.commitOnRemote('dev', {'b': 'origin\n'});
    final latest =
        await repo.commitOnRemote('dev', {'b': 'fork\n'}, remote: 'fork');
    expect((await _pull(repo)).exitCode, 0);
    expect(await repo.sha('dev'), latest);
  });

  test('follows an upstream that is a local branch', () async {
    await repo.run(['branch', '-q', 'topic', 'main']);
    await repo.run(['branch', '-q', '-u', 'work', 'topic']);
    expect((await _pull(repo, branch: 'topic')).exitCode, 0);
    expect(await repo.sha('topic'), await repo.sha('work'));
  });

  test('without an upstream it takes the same name on origin', () async {
    await repo.run(['branch', '--unset-upstream', 'dev']);
    final latest = await repo.commitOnRemote('dev', {'b': '1\n'});
    expect((await _pull(repo)).exitCode, 0);
    expect(await repo.sha('dev'), latest);
  });

  test('without an upstream, and with a tag of its name on origin', () async {
    await repo.run(['branch', '--unset-upstream', 'dev']);
    final tag = await repo.strayTag('dev');
    await repo.run(['push', '-q', 'origin', 'refs/tags/dev']);
    final latest = await repo.commitOnRemote('dev', {'b': '1\n'});
    expect((await _pull(repo)).exitCode, 0);
    expect(await repo.sha('refs/heads/dev'), latest);
    expect(await repo.sha('refs/tags/dev'), tag);
  });

  for (final missing in ['merge', 'remote']) {
    test('an upstream without "$missing" is none: the same name on origin',
        () async {
      await repo.addRemote('fork');
      await repo.run(['push', '-q', 'fork', 'main', 'dev']);
      await repo.run(['branch', '-q', '-u', 'fork/dev', 'dev']);
      await repo.run(['config', '--unset', 'branch.dev.$missing']);
      final latest = await repo.commitOnRemote('dev', {'b': 'origin\n'});
      expect((await _pull(repo)).exitCode, 0);
      expect(await repo.sha('dev'), latest);
    });
  }

  // Git dừng trước khi xóa FETCH_HEAD của lần fetch trước, thứ nhánh này đã có.
  test('a fetch that does not even start is not "nothing to do"', () async {
    expect((await _pull(repo)).exitCode, 0);
    await repo.run(['config', 'fetch.parallel', 'bad']);
    expect(await expectRefused(), contains('fetch.parallel'));
  });

  // Git không có ref theo dõi cho những upstream này, nên không kể tên chúng ra.
  group('an upstream without a tracking ref', () {
    setUp(() async {
      await repo.addRemote('fork');
      await repo.run(['push', '-q', 'fork', 'main', 'dev']);
      await repo.commitOnRemote('dev', {'b': 'origin\n'});
      await repo.run(['config', 'branch.dev.merge', 'refs/heads/dev']);
    });

    Future<void> followUrl() => repo
        .run(['config', 'branch.dev.remote', repo.remotePath('fork')]);

    test('that is a URL is followed, not origin', () async {
      await followUrl();
      final latest =
          await repo.commitOnRemote('dev', {'b': 'fork\n'}, remote: 'fork');
      final result = await _pull(repo);
      expect(await repo.sha('refs/heads/dev'), latest);
      expect(result.exitCode, 0, reason: result.log);
    });

    test('with another name is followed', () async {
      await followUrl();
      await repo.run(['config', 'branch.dev.merge', 'refs/heads/release/2']);
      final latest = await repo
          .commitOnRemote('release/2', {'b': 'fork\n'}, remote: 'fork');
      // Bắt đầu từ `main`, tổ tiên của nhánh kia.
      await repo.run(['update-ref', 'refs/heads/dev', 'refs/heads/main']);
      final result = await _pull(repo);
      expect(await repo.sha('refs/heads/dev'), latest);
      expect(result.exitCode, 0, reason: result.log);
    });

    test('that the refspec leaves out is followed, not origin', () async {
      await repo.run(['config', 'branch.dev.remote', 'fork']);
      await repo.run([
        'config', '--replace-all', 'remote.fork.fetch', //
        '+refs/heads/main:refs/remotes/fork/main',
      ]);
      await repo.run(['update-ref', '-d', 'refs/remotes/fork/dev']);
      final latest =
          await repo.commitOnRemote('dev', {'b': 'fork\n'}, remote: 'fork');
      final result = await _pull(repo);
      expect(await repo.sha('refs/heads/dev'), latest);
      expect(result.exitCode, 0, reason: result.log);
    });

    test('that is gone is not replaced by origin', () async {
      await followUrl();
      await repo.run(['push', '-q', 'fork', ':refs/heads/dev']);
      await expectRefused();
    });
  });

  test('a branch that is on no remote is left alone', () async {
    await repo.run(['branch', '-q', '--no-track', 'mine', 'dev']);
    expect(await expectRefused(branch: 'mine'), contains('mine'));
  });

  for (final setting in ['fetch.prune', 'remote.origin.prune']) {
    test('$setting does not delete a branch', () async {
      await repo.run(['config', setting, 'true']);
      final latest = await repo.commitOnRemote('dev', {'b': '1\n'});
      expect((await _pull(repo)).exitCode, 0);
      expect(await repo.sha('dev'), latest);

      await repo.run(['push', '-q', 'origin', ':refs/heads/dev']);
      await expectRefused();
      expect(await repo.sha('refs/heads/dev'), latest);
    });
  }
}
