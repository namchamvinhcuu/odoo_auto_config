// Phần chạy trong tiến trình riêng của `pr_dialogs_test.dart`: hai dialog tạo pull
// request, với một `gh` giả đứng đầu PATH. `gh` thật sẽ tạo pull request thật, nên file
// này dừng ngay nếu không được mở từ đó.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/screens/odoo_workspace/repo_create_pr_dialog.dart';
import 'package:odoo_auto_config/screens/other_projects/create_pr_dialog.dart';

import 'fake_gh.dart';
import 'folders.dart';
import 'git_dialogs.dart';
import 'git_remote.dart';
import 'git_repo.dart';
import 'widget_io.dart';

void main() {
  requireFakeGh();

  <String, Widget Function(String path)>{
    'CreatePRDialog': (path) => CreatePRDialog(
        projectName: 'p', projectPath: path, currentBranch: 'work'),
    'RepoCreatePRDialog': (path) => RepoCreatePRDialog(
        repoName: 'p', repoPath: path, currentBranch: 'work'),
  }.forEach((name, dialog) {
    group(name, () {
      /// Mở dialog ở `work`, thứ có một commit chưa push.
      Future<GitRepo> open(WidgetTester tester) async {
        final repo = await GitRemote.withBranches();
        await repo.run(['checkout', '-q', 'work']);
        await repo.commit({'b': '1\n'});
        await openGitDialog(tester, dialog(repo.root));
        return repo;
      }

      Future<void> create(WidgetTester tester) async {
        await tester.tap(find.text('Create Pull Request'));
        await gitIdle(tester);
      }

      testWidgets('pushes the branch, then asks gh', (tester) async {
        await tester.runAsync(() async {
          final repo = await open(tester);
          await repo.strayTag('work');
          await create(tester);
          expect((await repo.remoteRefs())['refs/heads/work'],
              await repo.sha('refs/heads/work'));
          expect(ghPrCalls(), [
            'pr create --base main --title work --body Merge `work` into `main`',
          ]);
          // Dialog không chờ output của gh, nên nó có thể tới sau dòng này.
          expect(gitLog(tester), contains('[+] Pull request created!'));
          expect(gitLog(tester), isNot(contains(startsWith('[-]'))));
        });
      });

      testWidgets('in a clone of one branch, git then knows it is on origin',
          (tester) async {
        await tester.runAsync(() async {
          final repo = await open(tester);
          await repo.run([
            'config', 'remote.origin.fetch', //
            '+refs/heads/main:refs/remotes/origin/main',
          ]);
          await repo.run(['update-ref', '-d', 'refs/remotes/origin/work']);
          await create(tester);
          expect((await repo.refs())['refs/remotes/origin/work'],
              await repo.sha('refs/heads/work'));
          expect(ghPrCalls(), hasLength(1));
        });
      });

      for (final (what, args, reason) in [
        (
          'another branch',
          ['checkout', '-q', 'dev'],
          'this repo is now on branch "dev", not on "work"',
        ),
        (
          'a detached HEAD',
          ['checkout', '-q', '--detach'],
          'this repo is not on any branch (detached HEAD)',
        ),
      ]) {
        testWidgets('on $what nothing is pushed and gh is not asked',
            (tester) async {
          await tester.runAsync(() async {
            final repo = await open(tester);
            await repo.run(args);
            final before = await repo.everything();
            await create(tester);
            expect(await repo.everything(), before);
            expect(ghPrCalls(), isEmpty);
            expect(gitLog(tester), [
              startsWith('[-] Nothing was done: $reason'),
            ]);
            // Dùng lại được sau khi về đúng nhánh.
            await repo.run(['checkout', '-q', 'work']);
            await create(tester);
            expect(ghPrCalls(), hasLength(1));
          });
        });
      }

      testWidgets('a switch during the push: no pull request', (tester) async {
        await tester.runAsync(() async {
          final repo = await open(tester);
          repo.hook('pre-push',
              "cat > /dev/null; '${repo.git}' symbolic-ref HEAD refs/heads/dev");
          await create(tester);
          expect(await repo.head(), 'refs/heads/dev');
          expect((await repo.remoteRefs())['refs/heads/work'],
              await repo.sha('work'));
          expect(ghPrCalls(), isEmpty);
          expect(gitLog(tester),
              contains(contains('on branch "dev", not on "work"')));
        });
      });

      testWidgets('a switch behind the question about unsaved work',
          (tester) async {
        await tester.runAsync(() async {
          final repo = await open(tester);
          repo.write('dirty', 'wip\n');
          await tester.tap(find.text('Create Pull Request'));
          for (var i = 0;
              i < 200 && find.text('Continue anyway').evaluate().isEmpty;
              i++) {
            await Future<void>.delayed(const Duration(milliseconds: 20));
            await tester.pump(const Duration(milliseconds: 50));
          }
          await tester.pump(const Duration(milliseconds: 400));
          await repo.run(['checkout', '-q', 'dev']);
          final before = await repo.everything();
          await tester.tap(find.text('Continue anyway'));
          await gitIdle(tester);
          expect(await repo.everything(), before);
          expect(ghPrCalls(), isEmpty);
          expect(gitLog(tester).single, contains('on branch "dev"'));
        });
      });

      testWidgets('closing the question about unsaved work leaves it unlocked',
          (tester) async {
        await tester.runAsync(() async {
          final repo = await open(tester);
          repo.write('dirty', 'wip\n');
          final before = await repo.everything();
          // Hai lần, vì sau lần đầu vẫn phải bấm lại được.
          for (var i = 0; i < 2; i++) {
            await tester.tap(find.text('Create Pull Request'));
            await pumpUntil(tester, 'câu hỏi',
                () => find.text('Continue anyway').evaluate().isNotEmpty);
            await tapAndSettle(tester, find.byTooltip('Close').last);
            expect(find.text('Continue anyway'), findsNothing);
          }
          expect(await repo.everything(), before);
          expect(ghPrCalls(), isEmpty);
          await closeGitDialog(tester);
        });
      });

      // Regression test cho bug B-M1: dialog khóa mãi, không nói lý do.
      for (final file in [false, true]) {
        testWidgets('opened without the folder (file: $file)', (tester) async {
          await tester.runAsync(() async {
            final repo = await GitRemote.withBranches();
            takeAway(repo.root, file: file);
            await openGitDialog(tester, dialog(repo.root));
            expect(tester.widget<Text>(find.textContaining('Exception')).data,
                noFolder(file: file));
            expect(find.text('Create Pull Request'), findsNothing);
            await closeGitDialog(tester);
          });
        });

        testWidgets('the folder is gone when it starts (file: $file)',
            (tester) async {
          await tester.runAsync(() async {
            final repo = await open(tester);
            final back = takeAway(repo.root, file: file);
            await create(tester);
            expect(gitLog(tester),
                [allOf(startsWith('[-] '), noFolder(file: file))]);
            expect(ghPrCalls(), isEmpty);

            back();
            await create(tester);
            expect(ghPrCalls(), hasLength(1));
            expect(gitLog(tester), contains('[+] Pull request created!'));
            await closeGitDialog(tester);
          });
        });
      }

      testWidgets('the folder is gone after the push', (tester) async {
        await tester.runAsync(() async {
          final repo = await open(tester);
          repo.beforeGit('''
[ "\$1" != push ] || {
  '${repo.git}' "\$@"; mv '${repo.root}' '${repo.root}.away'; exit 0
}''');
          await create(tester);
          expect(gitLog(tester).last, allOf(startsWith('[-] '), noFolder()));
          expect(ghPrCalls(), isEmpty);
          await closeGitDialog(tester);
        });
      });

      testWidgets('all output of the push comes before what follows',
          (tester) async {
        await tester.runAsync(() async {
          final repo = await open(tester);
          repo.beforeGit(lateOutput('push'));
          await create(tester);
          expect(gitLog(tester),
              containsAllInOrder([lateLine, '[~] Creating pull request...']));
        });
      });

      for (final (command, gone) in [
        ('branch', true), // lúc đang mở
        ('status', true),
        ('symbolic-ref', false),
        ('push', false),
        ('push', true),
      ]) {
        testWidgets('goes away during git $command (folder gone: $gone)',
            (tester) async {
          await tester.runAsync(() async {
            final repo = await GitRemote.withBranches();
            await repo.run(['checkout', '-q', 'work']);
            await repo.commit({'b': '1\n'});
            final HeldGit git;
            if (command == 'branch') {
              git = repo.hold(command);
              await startGitDialog(tester, dialog(repo.root));
            } else {
              await openGitDialog(tester, dialog(repo.root));
              git = repo.hold(command);
              await tester.tap(find.text('Create Pull Request'));
            }
            await dropGitDialog(tester, git,
                meanwhile: gone ? () => takeAway(repo.root) : null);
            expect(ghPrCalls(), isEmpty);
          });
        });
      }
    });
  });
}
