// Nút xóa nhánh trong dialog Git Branches, trên repo thật. Xóa cả trên origin thì hỏi `gh`
// trước, nên các test đó nằm trong `support/delete_branch_main.dart`.

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/delete_branch_dialog.dart';
import 'support/fake_gh.dart';
import 'support/git_dialogs.dart';
import 'support/git_remote.dart';

void main() {
  test(
      'delete here and on origin, with a fake gh',
      () => runWithFakeGh('delete_branch_main.dart',
          rows: 16,
          script: '[ "\$1" = pr ] || exit 0\n'
              r'cat "$root/gh.out"; exit "$(cat "$root/gh.code")"'),
      skip: Platform.isWindows,
      timeout: const Timeout(Duration(minutes: 3)));

  group('delete only here', () {
    testWidgets('leaves origin alone', (tester) async {
      await tester.runAsync(() async {
        final repo = await GitRemote.withBranches();
        final before = await repo.remoteRefs();
        await openBranches(tester, repo);
        await deleteWork(tester, onOrigin: false);
        expect(forceQuestion, findsNothing);
        expect(shownAsError(tester, 'Deleted branch work'), isFalse);
        expect(await repo.refs(), isNot(contains('refs/heads/work')));
        expect(await repo.remoteRefs(), before);
        await closeBranchDialog(tester);
      });
    });

    testWidgets('asks before it deletes commits that are nowhere else',
        (tester) async {
      await tester.runAsync(() async {
        final repo = await GitRemote.withBranches();
        await repo.run(['checkout', '-q', 'work']);
        await repo.commit({'local': '1\n'});
        await repo.run(['checkout', '-q', 'main']);
        final before = await repo.everything();
        await openBranches(tester, repo);

        await deleteWork(tester, onOrigin: false);
        expect(questionText(tester),
            'Branch "work" is not fully merged. Force delete?');
        await answer(tester, force: false);
        expect(await repo.everything(), before);

        await deleteWork(tester, onOrigin: false);
        await answer(tester, force: true);
        expect(shownAsError(tester, 'Force deleted branch work'), isFalse);
        expect(await repo.refs(), isNot(contains('refs/heads/work')));
        expect(await repo.remoteRefs(), contains('refs/heads/work'));
        await closeBranchDialog(tester);
      });
    });

    testWidgets('asks when it is not known what origin still has',
        (tester) async {
      await tester.runAsync(() async {
        final repo = await GitRemote.withBranches();
        repo.offline();
        await openBranches(tester, repo);
        final before = await repo.refs();
        Matcher doubt(String branch) => allOf(
            startsWith('Could not check whether other branches have the '
                'commits of "$branch", they may be lost: fatal: '),
            contains('does not appear to be a git repository'));

        await deleteWork(tester, onOrigin: false);
        expect(questionText(tester), doubt('work'));
        await answer(tester, force: false);
        expect(await repo.refs(), before);

        await deleteWork(tester, onOrigin: false);
        await answer(tester, force: true);
        expect(shownAsError(tester, 'Deleted branch work'), isFalse);
        expect(await repo.refs(), before..remove('refs/heads/work'));

        // Danh sách vừa được đọc lại, nhưng không ai hỏi origin.
        await deleteWork(tester, onOrigin: false, branch: 'dev');
        expect(questionText(tester), doubt('dev'));
        await answer(tester, force: false);

        repo.online();
        await tester.tap(find.byIcon(Icons.refresh));
        await gitIdle(tester);
        await deleteWork(tester, onOrigin: false, branch: 'dev');
        expect(forceQuestion, findsNothing);
        expect(await repo.refs(), isNot(contains('refs/heads/dev')));
        await closeBranchDialog(tester);
      });
    });

    testWidgets('an exception does not lock the dialog', (tester) async {
      await tester.runAsync(() async {
        final repo = await GitRemote.withBranches();
        await openBranches(tester, repo);
        Directory(repo.root).renameSync('${repo.root}.away');
        await deleteWork(tester, onOrigin: false);
        expect(shownAsError(tester, 'ProcessException'), isTrue);
        await closeBranchDialog(tester);
      });
    });
  });
}
