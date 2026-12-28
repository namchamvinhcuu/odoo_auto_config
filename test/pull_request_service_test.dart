// Những gì hai dialog tạo pull request hỏi git và đọc từ `gh`, trên repo thật. Hai dialog
// đó: `support/pr_dialogs_main.dart`.

import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/services/pull_request_service.dart';

import 'support/git_remote.dart';
import 'support/git_repo.dart';

void main() {
  // Regression test cho bug B-M6: link nào của `gh` cũng được coi là pull request.
  group('urlIn', () {
    for (final (line, url) in [
      ('https://github.com/o/r/pull/12', 'https://github.com/o/r/pull/12'),
      (
        'a pull request already exists: https://git.example.com/o/r/pull/7.',
        'https://git.example.com/o/r/pull/7',
      ),
      ('HTTP 401: Bad credentials (https://api.github.com/graphql)', null),
      ('Create it: https://github.com/o/r/pull/new/work', null),
      ('https://github.com/o/r/pulls', null),
      ('see https://cli.github.com/manual', null),
      ('', null),
    ]) {
      test('"$line"', () => expect(PullRequestService.urlIn(line), url));
    }
  });

  group('bases', () {
    /// Repo mà origin có [branches], và nhánh mặc định [head].
    Future<GitRepo> knows(List<String> branches, {String? head}) async {
      final repo = await GitRepo.create(committed: {'a': '1\n'});
      await repo.addRemote();
      const origin = 'refs/remotes/origin';
      for (final branch in branches) {
        await repo.run(['update-ref', '$origin/$branch', 'HEAD']);
      }
      if (head != null) {
        await repo.run(['symbolic-ref', '$origin/HEAD', '$origin/$head']);
      }
      return repo;
    }

    for (final (branches, head, base) in [
      (['dev', 'main', 'master'], 'dev', 'main'),
      (['17.0', 'dev', 'master'], '17.0', 'master'),
      (['17.0', 'dev'], '17.0', 'dev'),
      (['17.0', '18.0'], '18.0', '18.0'),
      (['17.0', '18.0'], null, '17.0'),
      // Nhánh mặc định là chính nhánh đang gộp.
      (['17.0', '18.0'], 'work', '17.0'),
      (['feature/HEAD', 'fix-HEAD-check'], null, 'feature/HEAD'),
      (<String>[], null, 'main'),
    ]) {
      test('$branches, default $head: $base', () async {
        final repo = await knows([...branches, 'work'], head: head);
        final found = await PullRequestService.bases(repo.root, 'work');
        expect(found.branches, branches);
        expect(found.base, base);
      });
    }

    test('main itself is not offered for main', () async {
      final repo = await knows(['dev', 'main'], head: 'main');
      final found = await PullRequestService.bases(repo.root, 'main');
      expect(found.branches, ['dev']);
      expect(found.base, 'dev');
    });

    test('a shallow clone lists what origin has, else what it stored',
        () async {
      final repo = await GitRepo.create(committed: {'a': '1\n'});
      await repo.addRemote();
      await repo.run([
        'push', '-q', 'origin', //
        'main:17.0', 'main:18.0', 'main:fix-HEAD', 'main:work',
      ]);
      await repo.run(['symbolic-ref', 'HEAD', 'refs/heads/18.0'],
          dir: repo.remotePath());
      final clone =
          await repo.cloneOrigin(['--depth', '1', '--branch', '17.0']);

      var found = await PullRequestService.bases(clone, 'work');
      expect(found.branches, ['17.0', '18.0', 'fix-HEAD']);
      expect(found.base, '18.0');

      repo.offline();
      found = await PullRequestService.bases(clone, 'work');
      expect(found.branches, ['17.0']);
      expect(found.base, '17.0');
    });
  });

  group('countNew', () {
    late GitRepo repo;

    setUp(() async {
      repo = await GitRemote.withBranches();
      await repo.run(['checkout', '-q', 'work']);
    });

    test('counts against what origin has now', () async {
      // Một tag tên như vậy không được làm git nhầm.
      await repo.strayTag('origin/main');
      expect(await PullRequestService.countNew(repo.root, 'main'), 1);
      expect(await PullRequestService.countNew(repo.root, 'work'), 0);
      // Người khác vừa gộp `work` vào `main`.
      await repo.run(
          ['update-ref', 'refs/heads/main', await repo.sha('work')],
          dir: repo.remotePath());
      expect(await PullRequestService.countNew(repo.root, 'main'), 0);
    });

    test('in a clone of one branch, another base can be counted', () async {
      final clone =
          await repo.cloneOrigin(['--single-branch', '--branch', 'work']);
      expect(await PullRequestService.countNew(clone, 'dev'), 1);
    });

    test('leaves the local branches alone, whatever is configured', () async {
      await repo.run([
        'config', 'remote.origin.fetch', '+refs/heads/*:refs/heads/*', //
      ]);
      await repo.commitOnRemote('main', {'m': '1\n'});
      final before = await repo.sha('refs/heads/main');
      expect(await PullRequestService.countNew(repo.root, 'main'), 1);
      expect(await repo.sha('refs/heads/main'), before);
    });

    test('without origin it uses what is stored', () async {
      repo.offline();
      expect(await PullRequestService.countNew(repo.root, 'main'), 1);
    });

    test('is unknown for a branch origin does not have', () async {
      expect(await PullRequestService.countNew(repo.root, 'nope'), isNull);
    });

    test('is unknown in a shallow clone, which fetches nothing for it',
        () async {
      final clone =
          await repo.cloneOrigin(['--depth', '1', '--branch', 'work']);
      final before = await repo.refs(dir: clone);
      expect(await PullRequestService.countNew(clone, 'main'), isNull);
      expect(await repo.refs(dir: clone), before);
    });
  });
}
