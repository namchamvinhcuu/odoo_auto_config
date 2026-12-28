// "Clean stale" trên repo thật: nhánh nào có commit không remote nào có thì phải nói ra và
// không được tích sẵn. Regression test cho bug B-M3 (mọi nhánh được tích sẵn rồi bị `-D`)
// và B-M11 (mất mạng trông như "không có nhánh nào").

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/screens/odoo_workspace/repo_branch_dialog.dart';
import 'package:odoo_auto_config/screens/odoo_workspace/repo_prune_dialog.dart';
import 'package:odoo_auto_config/screens/other_projects/prune_dialog.dart';
import 'package:odoo_auto_config/screens/other_projects/switch_branch_dialog.dart';
import 'package:odoo_auto_config/services/git_branch_service.dart';
import 'package:odoo_auto_config/widgets/stale_branch_tile.dart';
import 'package:path/path.dart' as p;

import 'support/git_dialogs.dart';
import 'support/git_remote.dart';
import 'support/git_repo.dart';

const _noneStale = 'No stale branches: apart from the one checked out, every '
    'branch that follows a remote branch still has it.';
const _offline = 'Could not update from the remote, so what is shown about it may be '
    'out of date: ';

/// `dev` và `work` đã mất trên origin. Commit của `dev` còn trong origin/main, commit của
/// `work` thì không ở remote nào.
Future<GitRepo> _staleRepo() async {
  final repo = await GitRemote.withBranches();
  await repo.run(['merge', '-q', 'dev']);
  await repo.run(['push', '-q', 'origin', 'main']);
  await repo.dropOnRemote('dev');
  await repo.dropOnRemote('work');
  return repo;
}

void main() {
  group('findStaleBranches', () {
    test('lists each one with its commit and what would be lost', () async {
      final repo = await _staleRepo();
      await repo.run(['checkout', '-q', 'work']);
      await repo.commit({'local': '1\n'});
      await repo.run(['checkout', '-q', 'main']);
      await repo.strayTag('work');
      // Không phải nhánh cũ: chưa từng có upstream.
      await repo.run(['branch', '--no-track', 'mine', 'main']);

      final result = await GitBranchService.findStaleBranches(repo.root);
      expect(result.error, isNull);
      expect(result.branches, unorderedEquals([
        (name: 'dev', sha: await repo.sha('refs/heads/dev'), unpushed: 0),
        (name: 'work', sha: await repo.sha('refs/heads/work'), unpushed: 2),
      ]));
    });

    test('never lists the branch that is checked out', () async {
      final repo = await _staleRepo();
      await repo.run(['checkout', '-q', 'work']);
      final result = await GitBranchService.findStaleBranches(repo.root);
      expect(result.error, isNull);
      expect(result.branches.map((b) => b.name), ['dev']);
    });

    test('a failed count is unknown, not 0', () async {
      final repo = await _staleRepo();
      repo.breakGit('rev-list');
      final result = await GitBranchService.findStaleBranches(repo.root);
      expect(result.error, isNull);
      expect(result.branches.map((b) => (b.name, b.unpushed)),
          unorderedEquals([('dev', null), ('work', null)]));
    });

    test('offline is an error', () async {
      final repo = await _staleRepo();
      repo.offline();
      final result = await GitBranchService.findStaleBranches(repo.root);
      expect(result.branches, isEmpty);
      expect(result.error, contains('does not appear to be a git repository'));
    });

    test('a list that git cannot give is an error', () async {
      final repo = await _staleRepo();
      repo.breakGit('for-each-ref', reason: 'fatal: no refs');
      final result = await GitBranchService.findStaleBranches(repo.root);
      expect(result.branches, isEmpty);
      expect(result.error, 'fatal: no refs');
    });

    test('a repo without origin has none', () async {
      final repo = await GitRepo.create(committed: {'a': '1\n'});
      final result = await GitBranchService.findStaleBranches(repo.root);
      expect(result.branches, isEmpty);
      expect(result.error, isNull);
    });
  });

  test('deleteBranches deletes only what is still as it was shown', () async {
    final repo = await _staleRepo();
    await repo.run(['branch', '-q', 'moved', 'work']);
    final shown = [
      for (final name in ['moved', 'dev', 'gone', 'busy'])
        (
          name: name,
          sha: await repo.sha(name == 'dev' ? 'dev' : 'work'),
          unpushed: 0,
        ),
    ];
    await repo.run(['branch', '-q', '-f', 'moved', 'main']);
    // Đang được mở trong một thư mục làm việc khác: git từ chối.
    await repo.run(
        ['worktree', 'add', '-q', '-b', 'busy', p.join(repo.temp, 'wt'), 'work']);

    final result = await GitBranchService.deleteBranches(repo.root, shown);
    expect(result.deleted, ['dev']);
    expect(result.failed, [
      'moved (moved has changed since it was checked)',
      'gone (gone has changed since it was checked)',
      startsWith('busy (error: '),
    ]);
    final left = (await repo.refs()).keys;
    expect(left, containsAll(['refs/heads/moved', 'refs/heads/busy']));
    expect(left, isNot(contains('refs/heads/dev')));
  });

  <String, Widget Function(List<StaleBranch> branches)>{
    'PruneDialog': (branches) => PruneDialog(branches: branches),
    'RepoPruneDialog': (branches) => RepoPruneDialog(branches: branches),
  }.forEach((name, dialog) {
    testWidgets('$name ticks only what loses nothing', (tester) async {
      const safe = (name: 'safe', sha: '1', unpushed: 0);
      const two = (name: 'two', sha: '2', unpushed: 2);
      const unknown = (name: 'unknown', sha: '3', unpushed: null);
      List<StaleBranch>? chosen;
      bigScreen(tester);
      await tester.pumpWidget(gitApp(Builder(
        builder: (context) => TextButton(
          onPressed: () async => chosen = await showDialog<List<StaleBranch>>(
              context: context,
              builder: (_) => dialog(const [safe, two, unknown])),
          child: const Text('open'),
        ),
      )));
      await tapAndSettle(tester, find.text('open'));

      Map<String, (bool, String?)> tiles() => {
            for (final tile in tester
                .widgetList<CheckboxListTile>(find.byType(CheckboxListTile)))
              (tile.title! as Text).data!: (
                tile.value!,
                (tile.subtitle as Text?)?.data,
              ),
          };
      expect(find.byType(StaleBranchTile), findsNWidgets(3));
      expect(tiles(), {
        'safe': (true, null),
        'two': (false, '2 commit(s) are on no remote: lost unless another branch has them'),
        'unknown': (
          false,
          'Could not check whether its commits are on a remote',
        ),
      });

      // Người dùng vẫn chọn được.
      await tapAndSettle(tester, find.text('unknown'));
      await tapAndSettle(tester, find.text('safe'));
      await tapAndSettle(tester, find.text('Delete 1 branch(es)'));
      expect(chosen, [unknown]);
    });
  });

  <String, Widget Function(String path)>{
    'SwitchBranchDialog': (path) => SwitchBranchDialog(
        projectPath: path,
        currentBranch: 'main',
        branchColor: (_) => Colors.blue,
        onSwitched: (_) {}),
    'RepoBranchDialog': (path) => RepoBranchDialog(
        repoName: 'p',
        repoPath: path,
        currentBranch: 'main',
        branchColor: (_) => Colors.blue,
        onChanged: (_) {}),
  }.forEach((name, dialog) {
    group('Clean stale in $name', () {
      Future<void> clean(WidgetTester tester) async {
        await tester.tap(find.text('Clean stale'));
        await gitIdle(tester);
        await tester.pump(const Duration(milliseconds: 400));
      }

      Future<void> delete(WidgetTester tester, int count) async {
        await tester.tap(find.text('Delete $count branch(es)'));
        await gitIdle(tester);
        await tester.pump(const Duration(milliseconds: 400));
      }

      testWidgets('keeps the only copy unless it is ticked', (tester) async {
        await tester.runAsync(() async {
          final repo = await _staleRepo();
          await openGitDialog(tester, dialog(repo.root));
          await clean(tester);
          expect(
              find.text('1 commit(s) are on no remote: lost unless another '
                  'branch has them'),
              findsOneWidget);
          await delete(tester, 1);
          expect(shownAsError(tester, 'Deleted: dev'), isFalse);
          expect((await repo.refs()).keys,
              ['refs/heads/main', 'refs/heads/work', 'refs/remotes/origin/main']);

          await clean(tester);
          await tapAndSettle(
              tester,
              find.descendant(
                  of: find.byType(StaleBranchTile),
                  matching: find.text('work')));
          await delete(tester, 1);
          expect(find.text('Deleted: work'), findsOneWidget);
          expect((await repo.refs()).keys,
              ['refs/heads/main', 'refs/remotes/origin/main']);
          await closeBranchDialog(tester);
        });
      });

      testWidgets('a branch that moved meanwhile stays, shown as an error',
          (tester) async {
        await tester.runAsync(() async {
          final repo = await _staleRepo();
          await repo.run(['branch', '-q', 'other', 'main']);
          await repo.run(['branch', '-q', '--set-upstream-to=origin/dev', 'other']);
          await openGitDialog(tester, dialog(repo.root));
          await clean(tester);
          await repo.run(['branch', '-q', '-f', 'other', 'work']);
          await delete(tester, 2);
          expect(
              shownAsError(tester,
                  'Deleted: dev\nFailed: other (other has changed since it was checked)'),
              isTrue);
          expect(await repo.sha('refs/heads/other'), await repo.sha('work'));
          await closeBranchDialog(tester);
        });
      });

      testWidgets('offline is not the same as none', (tester) async {
        await tester.runAsync(() async {
          final repo = await GitRemote.withBranches();
          await openGitDialog(tester, dialog(repo.root));
          await clean(tester);
          expect(shownAsError(tester, _noneStale), isFalse);

          repo.offline();
          await clean(tester);
          expect(shownAsError(tester, _offline), isTrue);
          expect(find.text(_noneStale), findsNothing);
          await closeBranchDialog(tester);
        });
      });

      testWidgets('"none" says that the checked-out branch is left out',
          (tester) async {
        await tester.runAsync(() async {
          final repo = await _staleRepo();
          await repo.run(['checkout', '-q', 'work']);
          await repo.run(['branch', '-q', '-D', 'dev']);
          await openGitDialog(tester, dialog(repo.root));
          await clean(tester);
          expect(shownAsError(tester, _noneStale), isFalse);
          expect(await repo.refs(), contains('refs/heads/work'));
          await closeBranchDialog(tester);
        });
      });

      testWidgets('an exception does not lock the dialog', (tester) async {
        await tester.runAsync(() async {
          final repo = await _staleRepo();
          await openGitDialog(tester, dialog(repo.root));
          // Thư mục biến mất lúc xóa, rồi cả lúc tìm.
          await clean(tester);
          Directory(repo.root).renameSync('${repo.root}.away');
          await delete(tester, 1);
          expect(shownAsError(tester, 'ProcessException'), isTrue);
          await clean(tester);
          expect(shownAsError(tester, 'ProcessException'), isTrue);
          await closeBranchDialog(tester);
          Directory('${repo.root}.away').renameSync(repo.root);
          expect(await repo.refs(), contains('refs/heads/dev'));
        });
      });
    });
  });
}
