// Phần chạy trong tiến trình riêng của `pr_dialogs_test.dart`: hai dialog tạo pull
// request, với một `gh` giả đứng đầu PATH. `gh` thật sẽ tạo pull request thật, nên file
// này dừng ngay nếu không được mở từ đó.

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/screens/odoo_workspace/repo_create_pr_dialog.dart';
import 'package:odoo_auto_config/screens/other_projects/create_pr_dialog.dart';
import 'package:path/path.dart' as p;

import 'fake_gh.dart';
import 'folders.dart';
import 'git_dialogs.dart';
import 'git_remote.dart';
import 'git_repo.dart';
import 'widget_io.dart';

// Mọi test phải nằm trong một trong hai group dưới đây: `pr_dialogs_test.dart` chạy từng
// group theo tên, test ở ngoài không bao giờ chạy. Group mới cần một dòng ở đó.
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
          expect(gitLog(tester).last, '[+] Pull request created!');
          expect(gitLog(tester), isNot(contains(startsWith('[-]'))));
        });
      });

      /// Địa chỉ mà nút "View in Browser" mở, qua một trình duyệt giả.
      Future<String> openedUrl(WidgetTester tester) async {
        final log = File(p.join(fakeGhRoot, 'browser.log'));
        if (log.existsSync()) log.deleteSync();
        for (final program in ['xdg-open', 'open']) {
          writeScript(p.join(fakeGhRoot, 'bin', program),
              "echo \"\$*\" > '${log.path}'");
        }
        await tester.tap(find.text('View in Browser'));
        await pumpUntil(tester, 'trình duyệt',
            () => log.existsSync() && log.readAsStringSync().endsWith('\n'));
        return log.readAsStringSync().trim();
      }

      bool canCreate(WidgetTester tester) => tester
          .widget<ButtonStyleButton>(find.ancestor(
              of: find.text('Create Pull Request'),
              matching: find.bySubtype<ButtonStyleButton>()))
          .enabled;

      for (final stream in [1, 2]) {
        testWidgets('a url that comes late is still there (stream $stream)',
            (tester) async {
          await tester.runAsync(() async {
            await open(tester);
            ghAnswers('(sleep 0.4; printf https://github.com/o/r/pull/12 '
                '>&$stream) &');
            await create(tester);
            expect(
                gitLog(tester),
                containsAllInOrder([
                  'https://github.com/o/r/pull/12',
                  '[+] Pull request created!',
                ]));
            expect(canCreate(tester), isFalse);
            expect(await openedUrl(tester), 'https://github.com/o/r/pull/12');
            await closeGitDialog(tester);
          });
        });
      }

      // Regression test: nothing happened when the browser did not open.
      testWidgets('a browser that does not open is an error in the log',
          (tester) async {
        await tester.runAsync(() async {
          await open(tester);
          ghAnswers('echo https://github.com/o/r/pull/12');
          await create(tester);
          final before = gitLog(tester);

          expect(await openedUrl(tester), 'https://github.com/o/r/pull/12');
          // Enough for an error line, had there been one.
          await Future<void>.delayed(const Duration(milliseconds: 300));
          await tester.pump();
          expect(gitLog(tester), before);

          for (final program in ['xdg-open', 'open']) {
            writeScript(p.join(fakeGhRoot, 'bin', program),
                'echo "no handler" >&2; exit 3');
          }
          await tester.tap(find.text('View in Browser'));
          await pumpUntil(tester, 'the error',
              () => gitLog(tester).length > before.length);
          expect(gitLog(tester).skip(before.length),
              [allOf(startsWith('[-] '), contains('no handler'))]);
          await closeGitDialog(tester);
        });
      });

      testWidgets('a pull request that already exists', (tester) async {
        await tester.runAsync(() async {
          await open(tester);
          ghAnswers('''
echo 'a pull request for branch "work" into branch "main" already exists:' >&2
echo 'https://github.com/o/r/pull/7' >&2
exit 1''');
          await create(tester);
          expect(
              gitLog(tester),
              containsAllInOrder([
                contains('already exists:'),
                'https://github.com/o/r/pull/7',
                contains('PR already exists. New commits have been pushed.'),
              ]));
          expect(gitLog(tester), isNot(contains(startsWith('[-]'))));
          expect(canCreate(tester), isFalse);
          expect(await openedUrl(tester), 'https://github.com/o/r/pull/7');
          await closeGitDialog(tester);
        });
      });

      // Regression test cho bug B-M6: link trong lời từ chối thành "đã có pull request".
      testWidgets('a refusal with a link in it is a failure', (tester) async {
        await tester.runAsync(() async {
          await open(tester);
          const refusal =
              'HTTP 401: Bad credentials (https://api.github.com/graphql)';
          ghAnswers("echo '$refusal' >&2; exit 1");
          await create(tester);
          expect(gitLog(tester).reversed.take(2),
              ['[-] Failed to create pull request', refusal]);
          expect(find.text('View in Browser'), findsNothing);
          expect(find.text('Created'), findsNothing);

          ghAnswers('echo https://github.com/o/r/pull/8');
          await create(tester);
          expect(ghPrCalls(), hasLength(2));
          expect(gitLog(tester).last, '[+] Pull request created!');
          expect(await openedUrl(tester), 'https://github.com/o/r/pull/8');
          await closeGitDialog(tester);
        });
      });

      testWidgets('all output of gh comes before the result', (tester) async {
        await tester.runAsync(() async {
          await open(tester);
          ghAnswers("(sleep 0.4; printf 'late \\377' >&2) & exit 1");
          await create(tester);
          expect(gitLog(tester).reversed.take(2),
              ['[-] Failed to create pull request', lateLine]);
        });
      });

      testWidgets('without main, the default branch of origin is the base',
          (tester) async {
        await tester.runAsync(() async {
          final repo = await GitRemote.withBranches();
          await repo.run(['push', '-q', 'origin', 'main:17.0', 'main:18.0']);
          await repo.dropOnRemote('main');
          await repo.dropOnRemote('dev');
          await repo.run(['fetch', '-q', '--prune']);
          await repo.run([
            'symbolic-ref', 'refs/remotes/origin/HEAD', //
            'refs/remotes/origin/18.0',
          ]);
          await repo.run(['checkout', '-q', 'work']);
          await openGitDialog(tester, dialog(repo.root));
          expect(find.text('There are no changes.'), findsNothing);
          await create(tester);
          expect(ghPrCalls().single, startsWith('pr create --base 18.0 '));
        });
      });

      testWidgets('a shallow clone: all bases, and it is not "no changes"',
          (tester) async {
        await tester.runAsync(() async {
          final repo = await GitRemote.withBranches();
          final clone =
              await repo.cloneOrigin(['--depth', '1', '--branch', 'work']);
          await openGitDialog(tester, dialog(clone));
          expect(find.text('There are no changes.'), findsNothing);
          expect(
              tester
                  .widget<DropdownButton<String>>(
                      find.byType(DropdownButton<String>))
                  .items!
                  .map((item) => item.value),
              ['dev', 'main']);
          await create(tester);
          expect(ghPrCalls().single, startsWith('pr create --base main '));
        });
      });

      Future<void> choose(WidgetTester tester, String base) async {
        await tapAndSettle(tester, find.byType(DropdownButton<String>));
        await tapAndSettle(tester, find.text(base).last);
      }

      testWidgets('a slow answer for the previous base is dropped',
          (tester) async {
        await tester.runAsync(() async {
          final repo = await GitRemote.withBranches();
          await repo.run(['checkout', '-q', 'work']);
          // `same` có mọi commit của `work`.
          await repo.run(['push', '-q', 'origin', 'work:same']);
          await openGitDialog(tester, dialog(repo.root));
          final noChanges = find.text('There are no changes.');
          expect(noChanges, findsNothing);
          await choose(tester, 'same');
          await pumpUntil(tester, 'không có gì mới',
              () => noChanges.evaluate().isNotEmpty);

          String file(String name) => p.join(repo.temp, name);
          repo.beforeGit('''
case "\$*" in
  fetch*same*) while [ ! -e '${file('go')}' ]; do sleep 0.02; done ;;
  rev-list*dev*) '${repo.git}' "\$@"; : > '${file('dev')}'; exit 0 ;;
  rev-list*same*) '${repo.git}' "\$@"; : > '${file('same')}'; exit 0 ;;
esac''');
          await choose(tester, 'dev');
          // Dòng chữ mất ngay khi chọn; câu trả lời này không được lẫn với câu sau.
          await pumpUntil(tester, 'câu trả lời đầu tiên cho dev',
              () => File(file('dev')).existsSync());
          File(file('dev')).deleteSync();
          expect(noChanges, findsNothing);

          await choose(tester, 'same');
          await choose(tester, 'dev');
          await pumpUntil(tester, 'câu trả lời cho dev',
              () => File(file('dev')).existsSync());
          fill(repo.temp, {'go': ''});
          await pumpUntil(tester, 'câu trả lời cho same',
              () => File(file('same')).existsSync());
          await Future<void>.delayed(const Duration(milliseconds: 200));
          await tester.pump();
          expect(noChanges, findsNothing);
          await create(tester);
          expect(ghPrCalls().single, startsWith('pr create --base dev '));
        });
      });

      testWidgets('an error while the base changes is shown', (tester) async {
        await tester.runAsync(() async {
          final repo = await open(tester);
          final back = takeAway(repo.root);
          await choose(tester, 'dev');
          await pumpUntil(tester, 'lỗi', () => gitLog(tester).isNotEmpty);
          expect(gitLog(tester), [allOf(startsWith('[-] '), noFolder())]);
          back();
          await create(tester);
          expect(ghPrCalls().single, startsWith('pr create --base dev '));
          await closeGitDialog(tester);
        });
      });

      if (name == 'RepoCreatePRDialog') {
        for (final folder in ['addons', 'addons/group', 'addons/group/sub']) {
          testWidgets('the token of the nearest script above $folder/repo',
              (tester) async {
            await tester.runAsync(() async {
              final repo = await GitRemote.withBranches();
              final path = p.join(repo.temp, 'project', folder, 'repo');
              await repo.run([
                'clone', '-q', '--branch', 'work', repo.remotePath(), path, //
              ]);
              fill(repo.temp, {
                'git-repositories.sh': 'TOKEN="fake-far"\n',
                'project/git-repositories.sh': 'TOKEN="fake-near"\n',
              });
              // Chưa `gh auth login`, nên app phải đưa token.
              ghAnswers('''
[ "\$1" != auth ] || exit 1
[ "\$1" != pr ] || echo "token=\$GH_TOKEN"''');
              await openGitDialog(tester, dialog(path));
              await create(tester);
              expect(gitLog(tester), contains('token=fake-near'));
            });
          });
        }
      }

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
        ('for-each-ref', true), // lúc đang mở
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
            if (command == 'for-each-ref') {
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
