// Hai dialog commit của một repo, khi nhánh bị đổi trong terminal lúc dialog đang mở:
// commit không được rơi vào nhánh khác.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/screens/odoo_workspace/repo_commit_dialog.dart';
import 'package:odoo_auto_config/screens/other_projects/simple_git_commit_dialog.dart';

import 'support/git_dialogs.dart';
import 'support/git_remote.dart';
import 'support/git_repo.dart';

void main() {
  <String, Widget Function(String path)>{
    'SimpleGitCommitDialog': (path) =>
        SimpleGitCommitDialog(projectName: 'p', projectPath: path),
    'RepoCommitDialog': (path) =>
        RepoCommitDialog(repoName: 'p', repoPath: path),
  }.forEach((name, dialog) {
    group(name, () {
      Finder field() => find.byType(TextField);

      Future<void> type(WidgetTester tester) async {
        await tester.enterText(field(), 'my message');
        await tester.pump();
      }

      Future<void> commit(WidgetTester tester) async {
        await tester.tap(find.widgetWithIcon(FilledButton, Icons.check));
        await gitIdle(tester);
      }

      for (final (what, args, reason) in [
        (
          'another branch',
          ['checkout', '-q', 'work'],
          'this repo is now on branch "work", not on "main"',
        ),
        (
          'a detached HEAD',
          ['checkout', '-q', '--detach'],
          'this repo is not on any branch (detached HEAD)',
        ),
      ]) {
        testWidgets('does not commit after a switch to $what', (tester) async {
          await tester.runAsync(() async {
            final repo = await GitRemote.withBranches();
            repo.write('dirty', 'mine\n');
            await openGitDialog(tester, dialog(repo.root));
            await type(tester);
            await repo.run(args);
            final before = await repo.everything();
            await commit(tester);
            expect(await repo.everything(), before);
            expect(gitLog(tester).last, contains('Nothing was done: $reason'));
            final message = tester.widget<TextField>(field());
            expect(message.controller!.text, 'my message');
            expect(message.enabled, isTrue);

            // Về đúng nhánh thì commit và push được ngay.
            await repo.run(['checkout', '-q', 'main']);
            await commit(tester);
            expect(await repo.subject('main'), 'my message');
            expect((await repo.remoteRefs())['refs/heads/main'],
                await repo.sha('main'));
          });
        });
      }

      testWidgets('commits on the new branch after a refresh', (tester) async {
        await tester.runAsync(() async {
          final repo = await GitRemote.withBranches();
          repo.write('dirty', 'mine\n');
          await openGitDialog(tester, dialog(repo.root));
          await repo.run(['checkout', '-q', 'work']);
          final main = await repo.sha('main');
          await tester.tap(find.byIcon(Icons.refresh));
          await gitIdle(tester);
          await type(tester);
          await commit(tester);
          expect(await repo.subject('work'), 'my message');
          expect(await repo.sha('main'), main);
        });
      });

      // Không có tên nhánh nào để so, và những commit này vẫn luôn được phép.
      testWidgets('commits when it was opened on a detached HEAD',
          (tester) async {
        await tester.runAsync(() async {
          final repo = await GitRemote.withBranches();
          await repo.run(['checkout', '-q', '--detach']);
          repo.write('dirty', 'mine\n');
          await openGitDialog(tester, dialog(repo.root));
          await type(tester);
          await commit(tester);
          expect(await repo.subject('HEAD'), 'my message');
        });
      });

      testWidgets('makes the first commit of a repo', (tester) async {
        await tester.runAsync(() async {
          final repo = await GitRepo.create();
          repo.write('a', '1\n');
          await openGitDialog(tester, dialog(repo.root));
          await type(tester);
          await commit(tester);
          expect(await repo.subject('main'), 'my message');
        });
      });
    });
  });
}
