// Dialog Git Branches trên repo thật, khi nhánh bị đổi trong terminal lúc dialog đang mở.
// Regression test cho bug: dialog push, merge hoặc tạo nhánh từ nhánh nó nhớ lúc mở.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/services/git_service.dart';
import 'package:odoo_auto_config/widgets/create_branch_dialog.dart';
import 'package:odoo_auto_config/widgets/git_branch_dialog.dart';
import 'package:path/path.dart' as p;

import 'support/folders.dart';
import 'support/git_dialogs.dart';
import 'support/git_remote.dart';
import 'support/git_repo.dart';
import 'support/widget_io.dart';

String _switched(String actual, String expected) =>
    'Nothing was done: this repo is now on branch "$actual", not on '
    '"$expected". It may have been switched outside this app. Check the branch, '
    'then try again.';
const _detached =
    'Nothing was done: this repo is not on any branch (detached HEAD). Switch to '
    'a branch first.';

void main() {
  /// Những gì dialog báo cho màn hình đã mở nó.
  late List<String> changes;

  setUp(() => changes = []);

  Widget dialog(GitRepo repo, String branch) => GitBranchDialog(
        path: repo.root,
        displayName: 'fixture',
        currentBranch: branch,
        branchColor: (_) => Colors.blue,
        onChanged: changes.add,
        pullDialogBuilder: (name, path, {targetBranch}) =>
            const SizedBox.shrink(),
        commitDialogBuilder: (name, path) => const SizedBox.shrink(),
        prDialogBuilder: (name, path, branch) => const SizedBox.shrink(),
        pruneDialogBuilder: (branches) => const SizedBox.shrink(),
      );

  Future<void> open(WidgetTester tester, GitRepo repo, String branch) =>
      openGitDialog(tester, dialog(repo, branch));

  Finder createButton() => find.widgetWithIcon(FilledButton, Icons.add);

  /// Chọn [base] (khi khác null) và tạo nhánh [name] trong dialog đang mở.
  Future<void> submit(WidgetTester tester, String name, {String? base}) async {
    if (base != null) {
      await tapAndSettle(tester, find.byType(DropdownButtonFormField<String>));
      await tapAndSettle(tester, find.text(base).last);
    }
    await tester.enterText(find.byType(TextField), name);
    await tester.pump();
    await tester.tap(find.descendant(
        of: find.byType(CreateBranchDialog),
        matching: find.widgetWithText(FilledButton, 'Create')));
    await pumpUntil(
        tester,
        'kết quả tạo nhánh',
        () =>
            find.byType(CreateBranchDialog).evaluate().isEmpty &&
            (find.text('Created and switched to $name').evaluate().isNotEmpty ||
                find.textContaining('Nothing was done').evaluate().isNotEmpty ||
                find.textContaining('Exception').evaluate().isNotEmpty ||
                find.textContaining('fatal: ').evaluate().isNotEmpty));
    await gitIdle(tester);
  }

  testWidgets('a branch that git refuses to switch to or to create: still on '
      'the old one', (tester) async {
    await tester.runAsync(() async {
      final repo = await GitRemote.withBranches();
      repo.write('dev.txt', 'mine\n');
      final before = await repo.everything();
      await open(tester, repo, 'main');
      await tester.tap(find.text('dev').first);
      await gitIdle(tester);
      expect(shownAsError(tester, 'would be overwritten'), isTrue);
      expect(shownBranch(tester), 'main');

      await tapAndSettle(tester, createButton());
      await submit(tester, 'dev');
      expect(shownAsError(tester, 'already exists'), isTrue);
      expect(shownBranch(tester), 'main');
      expect(changes, isEmpty);
      expect(await repo.everything(), before);
      await closeBranchDialog(tester);
    });
  });

  // Regression test cho bug B-M1: repo biến mất lúc dialog đang mở, và dialog khóa mãi.
  group('the folder is gone', () {
    for (final file in [false, true]) {
      testWidgets('switch to a branch (file: $file)', (tester) async {
        await tester.runAsync(() async {
          final repo = await GitRemote.withBranches();
          await open(tester, repo, 'main');
          final back = takeAway(repo.root, file: file);
          await tester.tap(find.text('dev').first);
          await gitIdle(tester);
          final reason = find.textContaining('ProcessException');
          expect(tester.widget<Text>(reason).data, noFolder(file: file));
          expect(shownAsError(tester, 'ProcessException'), isTrue);
          expect(shownBranch(tester), 'main');
          expect(changes, isEmpty);

          back();
          await tester.tap(find.text('dev').first);
          await gitIdle(tester);
          expect(shownAsError(tester, 'Switched to dev'), isFalse);
          expect(await repo.head(), 'refs/heads/dev');
          expect(shownBranch(tester), 'dev');
          expect(changes, ['dev']);
          await closeBranchDialog(tester);
        });
      });
    }

    testWidgets('create a branch', (tester) async {
      await tester.runAsync(() async {
        final repo = await GitRemote.withBranches();
        await open(tester, repo, 'main');
        await tapAndSettle(tester, createButton());
        final back = takeAway(repo.root);
        await submit(tester, 'new');
        expect(shownAsError(tester, 'No such file or directory'), isTrue);
        expect(shownBranch(tester), 'main');
        expect(changes, isEmpty);

        back();
        await tapAndSettle(tester, createButton());
        await submit(tester, 'new');
        expect(shownAsError(tester, 'Created and switched to new'), isFalse);
        expect(await repo.head(), 'refs/heads/new');
        expect(changes, ['new']);
        await closeBranchDialog(tester);
      });
    });

    // Repo không có origin, nên không có gì để mở trong trình duyệt.
    testWidgets('View on GitHub', (tester) async {
      await tester.runAsync(() async {
        final repo = await GitRepo.create(committed: {'a': '1\n'});
        await open(tester, repo, 'main');
        final back = takeAway(repo.root);
        final button = find.text('View on GitHub');
        await tester.tap(button);
        await pumpUntil(
            tester,
            'lý do',
            () => find
                .textContaining('No such file or directory')
                .evaluate()
                .isNotEmpty);
        expect(shownAsError(tester, 'No such file or directory'), isTrue);

        back();
        repo.takeCommands();
        await tester.tap(button);
        await pumpUntil(tester, 'git remote',
            () => repo.takeCommands().any((line) => line.startsWith('remote ')));
        await closeBranchDialog(tester);
      });
    });
  });

  group('while git works', () {
    /// Bắt đầu việc [what], thứ sẽ chạy `git checkout`.
    Future<void> start(WidgetTester tester, String what) async {
      if (what == 'switch') {
        await tester.tap(find.text('dev').first);
      } else {
        await tapAndSettle(tester, createButton());
        await tester.enterText(find.byType(TextField), 'dev2');
        await tester.pump();
        await tester.tap(find.descendant(
            of: find.byType(CreateBranchDialog),
            matching: find.widgetWithText(FilledButton, 'Create')));
      }
    }

    for (final what in ['switch', 'create']) {
      testWidgets('$what: the dialog is locked', (tester) async {
        await tester.runAsync(() async {
          final repo = await GitRemote.withBranches();
          await open(tester, repo, 'main');
          final git = repo.hold('checkout');
          await start(tester, what);
          await pumpUntil(
              tester,
              'checkout',
              () =>
                  git.reached &&
                  find.byType(CreateBranchDialog).evaluate().isEmpty);
          expect(
              tester
                  .widget<IconButton>(
                      find.widgetWithIcon(IconButton, Icons.close))
                  .onPressed,
              isNull);
          expect(tester.widget<FilledButton>(createButton()).enabled, isFalse);
          git.release();
          await gitIdle(tester);
          await closeBranchDialog(tester);
        });
      });

      for (final gone in [false, true]) {
        testWidgets('$what: the dialog goes away (folder gone: $gone)',
            (tester) async {
          await tester.runAsync(() async {
            final repo = await GitRemote.withBranches();
            await open(tester, repo, 'main');
            // `switch` hỏi show-ref trước, `create` hỏi symbolic-ref.
            final git = repo.hold(!gone
                ? 'checkout'
                : what == 'switch'
                    ? 'show-ref'
                    : 'symbolic-ref');
            await start(tester, what);
            await dropGitDialog(tester, git,
                meanwhile: gone ? () => takeAway(repo.root) : null);
            expect(changes, isEmpty);
            if (!gone) {
              expect(await repo.head(),
                  'refs/heads/${what == 'switch' ? 'dev' : 'dev2'}');
            }
          });
        });
      }
    }
  });

  group('the branch on screen', () {
    testWidgets('is the real one, and the caller hears about it',
        (tester) async {
      await tester.runAsync(() async {
        final repo = await GitRemote.withBranches();
        await open(tester, repo, 'work');
        expect(shownBranch(tester), 'main');
        expect(changes, ['main']);

        await repo.run(['checkout', '-q', 'dev']);
        await tester.tap(find.byIcon(Icons.refresh));
        await gitIdle(tester);
        expect(shownBranch(tester), 'dev');
        expect(changes, ['main', 'dev']);
      });
    });

    testWidgets('is not reported when it is the same', (tester) async {
      await tester.runAsync(() async {
        final repo = await GitRemote.withBranches();
        await repo.strayTag('main');
        await open(tester, repo, 'main');
        expect(shownBranch(tester), 'main');
        expect(changes, isEmpty);
      });
    });

    testWidgets('stays when git cannot tell it', (tester) async {
      await tester.runAsync(() async {
        final repo = await GitRepo.create();
        await open(tester, repo, 'main');
        expect(shownBranch(tester), 'main');
        expect(changes, isEmpty);
      });
    });
  });

  testWidgets('push is refused on another branch, then shows that branch',
      (tester) async {
    await tester.runAsync(() async {
      final repo = await GitRemote.withBranches();
      await repo.commit({'b': '1\n'});
      await open(tester, repo, 'main');
      await repo.run(['checkout', '-q', 'work']);
      await repo.commit({'c': '1\n'});
      final before = await repo.everything();

      await tester.tap(find.widgetWithText(FilledButton, 'Push'));
      await gitIdle(tester);
      expect(await repo.everything(), before);
      expect(find.text(_switched('work', 'main')), findsOneWidget);
      expect(shownBranch(tester), 'work');
      expect(changes, ['work']);

      // Bây giờ màn hình đúng rồi, nên push được.
      await tester.tap(find.widgetWithText(FilledButton, 'Push'));
      await gitIdle(tester);
      expect((await repo.remoteRefs())['refs/heads/work'],
          await repo.sha('work'));
      expect((await repo.remoteRefs())['refs/heads/main'],
          isNot(await repo.sha('main')));
    });
  });

  group('merge', () {
    /// Mở câu hỏi merge với `dev`, làm [outside], rồi chọn hướng có [arrow].
    Future<void> merge(WidgetTester tester, GitRepo repo, IconData arrow,
        [Future<void> Function()? outside]) async {
      await repo.run(['checkout', '-q', 'work']);
      await open(tester, repo, 'work');
      await tapAndSettle(tester, branchButton('dev', 'Merge'));
      await outside?.call();
      await tester.tap(find.widgetWithIcon(ListTile, arrow));
      await gitIdle(tester);
    }

    for (final (direction, arrow) in [
      ('into the current branch', Icons.arrow_back),
      ('into the other branch', Icons.arrow_forward),
    ]) {
      testWidgets('$direction is refused after a switch outside the app',
          (tester) async {
        await tester.runAsync(() async {
          final repo = await GitRemote.withBranches();
          late Object before;
          await merge(tester, repo, arrow, () async {
            await repo.run(['checkout', '-q', 'main']);
            before = await repo.everything();
          });
          expect(await repo.everything(), before);
          expect(find.text(_switched('main', 'work')), findsOneWidget);
          expect(shownBranch(tester), 'main');
          expect(changes, ['main']);
        });
      });

      testWidgets('$direction is refused on a detached HEAD', (tester) async {
        await tester.runAsync(() async {
          final repo = await GitRemote.withBranches();
          await merge(tester, repo, arrow,
              () => repo.run(['checkout', '-q', '--detach']));
          expect(find.text(_detached), findsOneWidget);
          expect(await repo.head(), await repo.sha('work'));
        });
      });
    }

    testWidgets('is refused while another merge is unfinished', (tester) async {
      await tester.runAsync(() async {
        final repo = await GitRemote.withBranches();
        await leaveUnfinished(
            repo, 'a merge that is resolved but not committed');
        await open(tester, repo, 'work');
        final before = await repo.everything();
        await tapAndSettle(tester, branchButton('dev', 'Merge'));
        await tester.tap(find.widgetWithIcon(ListTile, Icons.arrow_back));
        await gitIdle(tester);
        expect(await repo.everything(), before);
        expect(
            find.text('A rebase, merge, cherry-pick or revert is already in '
                'progress in this repo. Finish or abort it in a terminal first.'),
            findsOneWidget);
      });
    });

    testWidgets('goes in the chosen direction', (tester) async {
      await tester.runAsync(() async {
        final repo = await GitRemote.withBranches();
        final work = await repo.sha('work');
        await merge(tester, repo, Icons.arrow_forward);
        expect(find.text('Merged work into dev and pushed'), findsOneWidget);
        expect(await repo.sha('work'), work);
        expect((await repo.parents('dev'))[1], work);
        expect(shownBranch(tester), 'work');
      });
    });
  });

  group('create a branch', () {
    testWidgets('from the shown branch is refused after a switch',
        (tester) async {
      await tester.runAsync(() async {
        final repo = await GitRemote.withBranches();
        await open(tester, repo, 'main');
        await tapAndSettle(tester, createButton());
        await repo.run(['checkout', '-q', 'work']);
        final before = await repo.everything();
        await submit(tester, 'new');
        expect(await repo.everything(), before);
        expect(find.text(_switched('work', 'main')), findsOneWidget);
        expect(shownBranch(tester), 'work');
        expect(changes, ['work']);
      });
    });

    // Lúc đó dialog còn hiện nhánh mà màn hình trước nhớ, và chưa có danh sách.
    testWidgets('has to wait for the branch list', (tester) async {
      await tester.runAsync(() async {
        final repo = await GitRemote.withBranches();
        final go = p.join(repo.temp, 'go');
        GitService.debugOverrideCachedGitPath(writeScript(
            p.join(repo.temp, 'slow', 'git'),
            'if [ "\$1" = fetch ]; then\n'
            "  while [ ! -e '$go' ]; do sleep 0.05; done\n"
            'fi\n'
            "exec '${repo.git}' \"\$@\""));
        bigScreen(tester);
        await tester.pumpWidget(gitApp(dialog(repo, 'work')));
        for (var i = 0; i < 10; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
          await tester.pump(const Duration(milliseconds: 20));
        }
        expect(find.byType(CircularProgressIndicator), findsOneWidget);
        final early = tester.widget<FilledButton>(createButton()).enabled;
        fill(repo.temp, {'go': ''});
        await gitIdle(tester);
        expect(early, isFalse);
        expect(tester.widget<FilledButton>(createButton()).enabled, isTrue);
        expect(shownBranch(tester), 'main');
      });
    });

    // Trước commit đầu tiên thì danh sách rỗng, nhưng nhánh trên màn hình vẫn có tên.
    testWidgets('is refused after a switch, even when no branch is listed',
        (tester) async {
      await tester.runAsync(() async {
        final repo = await GitRepo.create();
        await open(tester, repo, 'main');
        await tapAndSettle(tester, createButton());
        await repo.run(['symbolic-ref', 'HEAD', 'refs/heads/other']);
        await submit(tester, 'new');
        expect(await repo.run(['symbolic-ref', 'HEAD']), 'refs/heads/other\n');
        expect(find.text(_switched('other', 'main')), findsOneWidget);
      });
    });

    testWidgets('on an orphan branch, next to other branches', (tester) async {
      await tester.runAsync(() async {
        final repo = await GitRemote.withBranches();
        await repo.run(['checkout', '-q', '--orphan', 'fresh']);
        await open(tester, repo, '');
        await tapAndSettle(tester, createButton());
        expect(find.byType(CreateBranchDialog), findsOneWidget);
        await submit(tester, 'new', base: 'dev');
        expect(await repo.sha('refs/heads/new'), await repo.sha('dev'));
      });
    });

    testWidgets('from another base works from anywhere', (tester) async {
      await tester.runAsync(() async {
        final repo = await GitRemote.withBranches();
        await open(tester, repo, 'main');
        await tapAndSettle(tester, createButton());
        await repo.run(['checkout', '-q', 'work']);
        await submit(tester, 'new', base: 'dev');
        expect(await repo.sha('new'), await repo.sha('dev'));
        expect(await repo.head(), 'refs/heads/new');
        expect(shownBranch(tester), 'new');
        expect(changes, ['new']);
      });
    });

    for (final base in ['dev', 'origin/dev']) {
      testWidgets('from $base, not from the tag of that name', (tester) async {
        await tester.runAsync(() async {
          final repo = await GitRemote.withBranches();
          await repo.strayTag(base);
          // Nhánh local và nhánh trên origin khác nhau.
          await repo.run(['checkout', '-q', 'dev', '--']);
          await repo.commit({'b': '1\n'});
          await repo.run(['checkout', '-q', 'main']);
          final expected = await repo.sha(
              base == 'dev' ? 'refs/heads/dev' : 'refs/remotes/origin/dev');
          await open(tester, repo, 'main');
          await tapAndSettle(tester, createButton());
          await submit(tester, 'new', base: base);
          expect(find.text('Created and switched to new'), findsOneWidget);
          expect(await repo.sha('refs/heads/new'), expected);
          expect(
              await repo.run(
                  ['for-each-ref', '--format=%(upstream)', 'refs/heads/new']),
              '\n');
        });
      });
    }

    testWidgets('on a detached HEAD starts there', (tester) async {
      await tester.runAsync(() async {
        final repo = await GitRemote.withBranches();
        await repo.run(['checkout', '-q', '--detach', 'work']);
        // Màn hình đã mở dialog không biết nhánh nào.
        await open(tester, repo, '');
        await tapAndSettle(tester, createButton());
        expect(find.byType(CreateBranchDialog), findsOneWidget);
        await submit(tester, 'new');
        expect(await repo.head(), 'refs/heads/new');
        expect(await repo.sha('new'), await repo.sha('work'));
        expect(shownBranch(tester), 'new');
      });
    });

    for (final shown in ['', 'main']) {
      testWidgets('before the first commit, opened with "$shown"',
          (tester) async {
        await tester.runAsync(() async {
          final repo = await GitRepo.create();
          await open(tester, repo, shown);
          await tapAndSettle(tester, createButton());
          expect(find.byType(CreateBranchDialog), findsOneWidget);
          await submit(tester, 'new');
          expect(await repo.run(['symbolic-ref', 'HEAD']), 'refs/heads/new\n');
          expect(changes, ['new']);
        });
      });
    }

    testWidgets('closing it does nothing', (tester) async {
      await tester.runAsync(() async {
        final repo = await GitRemote.withBranches();
        await open(tester, repo, 'main');
        final before = await repo.everything();
        await tapAndSettle(tester, createButton());
        await tester.enterText(find.byType(TextField), 'new');
        await tester.pump();
        await tester.tap(find.descendant(
            of: find.byType(CreateBranchDialog),
            matching: find.byIcon(Icons.close)));
        // Vẽ cả đoạn dialog mờ dần: ở đó ô nhập từng dùng controller đã hủy.
        for (var i = 0; i < 20; i++) {
          await tester.pump(const Duration(milliseconds: 20));
        }
        expect(find.byType(CreateBranchDialog), findsNothing);
        expect(tester.takeException(), isNull);
        expect(await repo.everything(), before);
      });
    });

    testWidgets('needs a name', (tester) async {
      await tester.runAsync(() async {
        final repo = await GitRemote.withBranches();
        await open(tester, repo, 'main');
        await tapAndSettle(tester, createButton());
        await tester.enterText(find.byType(TextField), '  ');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        for (var i = 0; i < 5; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(find.byType(CreateBranchDialog), findsOneWidget);
        final button = find.descendant(
            of: find.byType(CreateBranchDialog),
            matching: find.widgetWithText(FilledButton, 'Create'));
        expect(tester.widget<FilledButton>(button).enabled, isFalse);
      });
    });
  });
}
