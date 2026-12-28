// Publish một nhánh mới từ clone nông, trên repo thật. Một clone nông chỉ biết nhánh nó được
// clone từ đó, nên sau `push -u` git vẫn không có origin/<nhánh>: nút Publish còn mãi và mỗi
// lần bấm đẩy thêm một commit rỗng. Hai dialog pull request: `support/pr_dialogs_main.dart`.

import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/screens/odoo_workspace/git_action_dialog.dart';
import 'package:odoo_auto_config/screens/odoo_workspace/repo_info.dart';
import 'package:odoo_auto_config/screens/other_projects/simple_git_push_dialog.dart';
import 'package:odoo_auto_config/services/git_branch_service.dart';
import 'package:path/path.dart' as p;

import 'support/git_dialogs.dart';
import 'support/folders.dart';
import 'support/git_remote.dart';
import 'support/git_repo.dart';

/// Clone nông của `main` (hai commit trên origin), đang đứng ở nhánh mới `mine` với một
/// commit.
Future<(GitRepo, String)> _cloned() async {
  final repo = await GitRemote.withBranches();
  await repo.commit({'a': '2\n'});
  await repo.run(['push', '-q', 'origin', 'main']);
  final clone = await repo.cloneOrigin(['--depth', '1']);
  await repo.run(['checkout', '-q', '-b', 'mine'], dir: clone);
  await repo.commit({'mine': '1\n'}, dir: clone);
  return (repo, clone);
}

Future<void> _publish(String path) async => expect(
    (await GitBranchService.publishBranch(path, 'mine')).success, isTrue);

void main() {
  <String, Future<void> Function(WidgetTester tester, String path)>{
    'publishBranch': (tester, path) async {
      final result = await GitBranchService.publishBranch(path, 'mine');
      expect(result, (success: true, output: 'Published mine to origin'));
    },
    'SimpleGitPushDialog': (tester, path) async {
      await openGitDialog(
          tester,
          SimpleGitPushDialog(
              projectName: 'p', projectPath: path, publishBranch: 'mine'));
      expect(gitLog(tester), contains('[+] Pushed!'));
    },
    'GitActionDialog': (tester, path) async {
      await openGitDialog(
          tester,
          GitActionDialog(
              title: 't',
              repos: [RepoInfo(name: 'r', path: path)..branch = 'mine'],
              action: 'publish',
              onDone: () {}));
      expect(gitLog(tester), contains('[+] r: published'));
    },
  }.forEach((name, publish) {
    testWidgets('$name in a depth-1 clone: the branch is on origin',
        (tester) async {
      await tester.runAsync(() async {
        final (repo, clone) = await _cloned();
        await publish(tester, clone);
        final before = await repo.refs(dir: clone);

        // Hai lần, như khi mở lại dialog Git Branches.
        for (var i = 0; i < 2; i++) {
          expect(await GitBranchService.fetchAllBranches(clone), isNull);
          final branches = await GitBranchService.loadBranches(clone);
          expect(branches.hasUpstream, isTrue);
          expect(branches.remote, unorderedEquals(['main', 'mine']));
          expect(
              await GitBranchService.loadPublishableCount(clone,
                  hasUpstream: branches.hasUpstream, branch: 'mine'),
              0);
        }
        // Fetch không đổi gì, và clone vẫn nông: một commit của main, không nhánh khác.
        expect(await repo.refs(dir: clone), before);
        expect(before['refs/remotes/origin/mine'],
            (await repo.remoteRefs())['refs/heads/mine']);
        Future<String> one(List<String> args) async =>
            (await repo.run(args, dir: clone)).trim();
        expect(await one(['rev-parse', '--is-shallow-repository']), 'true');
        expect(await one(['rev-list', '--count', 'origin/main']), '1');
      });
    });
  });

  test('leads/mine after mine: both are on origin', () async {
    // Refspec của `mine` cũng khớp `leads/mine`, nhưng cất nó dưới một tên khác.
    final (repo, clone) = await _cloned();
    await _publish(clone);
    await repo.run(['checkout', '-q', '-b', 'leads/mine'], dir: clone);
    await repo.commit({'leads': '1\n'}, dir: clone);
    final result = await GitBranchService.publishBranch(clone, 'leads/mine');
    expect(result.success, isTrue);
    for (final when in ['sau khi publish', 'sau khi fetch']) {
      final branches = await GitBranchService.loadBranches(clone);
      expect(branches.remote, unorderedEquals(['main', 'mine', 'leads/mine']),
          reason: when);
      expect(branches.hasUpstream, isTrue, reason: when);
      expect((await repo.refs(dir: clone))['refs/remotes/origin/leads/mine'],
          (await repo.remoteRefs())['refs/heads/leads/mine'],
          reason: when);
      expect(await GitBranchService.fetchAllBranches(clone), isNull);
    }
  });

  testWidgets('a push that failed is not taken for published', (tester) async {
    await tester.runAsync(() async {
      final (repo, clone) = await _cloned();
      Future<Object> known() async => [
            await repo.refs(dir: clone),
            await repo.run(['config', '--get-all', 'remote.origin.fetch'],
                dir: clone),
          ];
      final before = await known();
      repo.offline();
      await openGitDialog(
          tester,
          SimpleGitPushDialog(
              projectName: 'p', projectPath: clone, publishBranch: 'mine'));
      expect(gitLog(tester), contains(startsWith('[-] ')));
      expect(await known(), before);
    });
  });

  test('git pull still works after the published branch is gone on origin',
      () async {
    final (repo, clone) = await _cloned();
    await _publish(clone);
    await repo.dropOnRemote('mine');
    await repo.run(['checkout', '-q', 'main'], dir: clone);
    var file = 0;
    Future<void> pulls(String when) async {
      final pushed = await repo.commitOnRemote('main', {'${file++}': '1\n'});
      await repo.run(['pull', '-q', '--ff-only'], dir: clone);
      expect(await repo.sha('main', dir: clone), pushed, reason: when);
    }

    await pulls('trước khi mở dialog');
    expect(await GitBranchService.fetchAllBranches(clone), isNull);
    await pulls('sau lần fetch của dialog');
    final stale = await GitBranchService.findStaleBranches(clone);
    expect(stale.error, isNull);
    expect(stale.branches.map((b) => b.name), ['mine']);
    final result = await GitBranchService.deleteBranches(clone, stale.branches);
    expect(result.deleted, ['mine']);
    await pulls('sau khi xóa nhánh ở đây');
  });

  test('a commit made during the push is not taken for published', () async {
    final (repo, clone) = await _cloned();
    writeScript(p.join(clone, '.git/hooks/pre-push'), '''
cat > /dev/null
'${repo.git}' commit -q --allow-empty -m later''');
    await _publish(clone);
    final onOrigin = (await repo.remoteRefs())['refs/heads/mine'];
    final refs = await repo.refs(dir: clone);
    expect(refs['refs/heads/mine'], isNot(onOrigin));
    expect(refs['refs/remotes/origin/mine'], onOrigin);
    expect((await GitBranchService.loadBranches(clone)).aheadRemote, 1);
  });

  for (final other in ['xmine', 'fixes/mine']) {
    test('does not get $other, whose name ends the same', () async {
      final (repo, clone) = await _cloned();
      await repo.run(['push', '-q', 'origin', 'work:refs/heads/$other']);
      await _publish(clone);
      expect(await GitBranchService.fetchAllBranches(clone), isNull);
      await repo.run(['fetch', '-q', 'origin'], dir: clone);
      expect(
          (await repo.refs(dir: clone))
              .keys
              .where((r) => r.startsWith('refs/remotes/')),
          unorderedEquals([
            'refs/remotes/origin/HEAD', //
            'refs/remotes/origin/main', 'refs/remotes/origin/mine',
          ]));
    });
  }
}
