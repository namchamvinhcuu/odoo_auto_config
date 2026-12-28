// Phần chạy trong tiến trình riêng của `git_branch_delete_dialog_test.dart`: xóa nhánh ở đây
// và trên origin, với một `gh` giả. Regression test cho bug B-M3: commit chỉ nhánh đó có bị
// mất mà không ai hỏi, và `gh` hỏng được coi là "không có pull request".

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'delete_branch_dialog.dart';
import 'fake_gh.dart';
import 'git_dialogs.dart';
import 'git_remote.dart';
import 'git_repo.dart';

const _onlyCopy = '1 commit(s) exist only on "work". Deleting it here and on the '
    'remote loses them.';
const _prUnknown =
    'Could not check whether "work" has an open pull request.';
const _bothDeleted = 'Force deleted branch work\nDeleted remote branch work';

void main() {
  requireFakeGh();

  /// `gh pr list` in ra [out] và kết thúc với [code].
  void gh(String out, [int code = 0]) {
    File(p.join(fakeGhRoot, 'gh.out')).writeAsStringSync(out);
    File(p.join(fakeGhRoot, 'gh.code')).writeAsStringSync('$code');
  }

  setUp(() => gh('[]\n'));

  /// Mọi commit của `work` cũng có trên main, ở đây và trên origin.
  Future<GitRepo> merged() async {
    final repo = await GitRemote.withBranches();
    await repo.run(['merge', '-q', 'work']);
    await repo.run(['push', '-q', 'origin', 'main']);
    return repo;
  }

  Future<void> expectBothDeleted(GitRepo repo) async {
    expect((await repo.refs()).keys.where((r) => r.endsWith('/work')), isEmpty);
    expect(await repo.remoteRefs(), isNot(contains('refs/heads/work')));
  }

  testWidgets('commits that are only there: asks, and closing it keeps them',
      (tester) async {
    await tester.runAsync(() async {
      final repo = await GitRemote.withBranches();
      final before = await repo.everything();
      await openBranches(tester, repo);
      await deleteWork(tester, onOrigin: true);
      expect(questionText(tester), _onlyCopy);
      expect(await repo.everything(), before);
      await answer(tester, force: false);
      expect(await repo.everything(), before);

      await deleteWork(tester, onOrigin: true);
      await answer(tester, force: true);
      expect(shownAsError(tester, _bothDeleted), isFalse);
      await expectBothDeleted(repo);
      await closeBranchDialog(tester);
    });
  });

  testWidgets('counts what somebody pushed after the dialog was opened',
      (tester) async {
    await tester.runAsync(() async {
      final repo = await merged();
      await openBranches(tester, repo);
      await repo.commitOnRemote('work', {'theirs': '1\n'});
      final remote = await repo.remoteRefs();
      await deleteWork(tester, onOrigin: true);
      expect(questionText(tester), _onlyCopy);
      await answer(tester, force: false);
      expect(await repo.remoteRefs(), remote);
      expect(await repo.refs(), contains('refs/heads/work'));
    });
  });

  testWidgets('commits that are also elsewhere: no question', (tester) async {
    await tester.runAsync(() async {
      final repo = await merged();
      // Nhánh đang đứng không có chúng: `git branch -d` sẽ từ chối.
      await repo.run(['checkout', '-q', 'dev']);
      await repo.strayTag('work');
      await openBranches(tester, repo);
      await deleteWork(tester, onOrigin: true);
      expect(forceQuestion, findsNothing);
      expect(shownAsError(tester, _bothDeleted), isFalse);
      expect((await repo.refs()).keys, isNot(contains('refs/heads/work')));
      expect(await repo.remoteRefs(), isNot(contains('refs/heads/work')));
      expect(ghPrCalls(),
          ['pr list --head work --state open --json number --limit 1']);
    });
  });

  testWidgets('a push behind the question survives on origin', (tester) async {
    await tester.runAsync(() async {
      final repo = await GitRemote.withBranches();
      await openBranches(tester, repo);
      await deleteWork(tester, onOrigin: true);
      final pushed = await repo.commitOnRemote('work', {'theirs': '1\n'});
      await answer(tester, force: true);
      expect((await repo.remoteRefs())['refs/heads/work'], pushed);
      expect(shownAsError(tester, 'Remote: '), isTrue);
      expect(find.textContaining('stale info'), findsOneWidget);
      await closeBranchDialog(tester);
    });
  });

  testWidgets('a commit behind the question: nothing is deleted',
      (tester) async {
    await tester.runAsync(() async {
      final repo = await GitRemote.withBranches();
      await openBranches(tester, repo);
      await deleteWork(tester, onOrigin: true);
      await repo.run(['branch', '-q', '-f', 'work', 'dev']);
      final before = await repo.everything();
      await answer(tester, force: true);
      expect(await repo.everything(), before);
      expect(shownAsError(tester, 'work has changed since it was checked'),
          isTrue);
      await closeBranchDialog(tester);
    });
  });

  testWidgets('offline: asks, with the reason of git', (tester) async {
    await tester.runAsync(() async {
      final repo = await merged();
      await openBranches(tester, repo);
      final before = await repo.everything();
      repo.offline();
      await deleteWork(tester, onOrigin: true);
      expect(
          questionText(tester),
          allOf(
              startsWith('Could not check whether other branches have the '
                  'commits of "work", they may be lost: fatal: '),
              contains('does not appear to be a git repository')));
      await answer(tester, force: false);
      repo.online();
      expect(await repo.everything(), before);
    });
  });

  testWidgets('an open pull request blocks it', (tester) async {
    await tester.runAsync(() async {
      gh('[{"number":7}]\n');
      final repo = await merged();
      final before = await repo.everything();
      await openBranches(tester, repo);
      await deleteWork(tester, onOrigin: true);
      expect(forceQuestion, findsNothing);
      expect(
          shownAsError(
              tester, 'Cannot delete remote branch "work" — has open PR.'),
          isTrue);
      expect(await repo.everything(), before);
      await closeBranchDialog(tester);
    });
  });

  for (final (what, out, code) in [
    ('gh is missing', 'sh: gh: not found\n', 127),
    ('gh is not logged in', '', 4),
    ('gh fails after an empty list', '[]\n', 1),
    ('the answer is no JSON', 'A new release of gh is available\n', 0),
    ('the answer is empty', '', 0),
    ('the answer is no list', '{"message":"Not Found"}\n', 0),
  ]) {
    testWidgets('$what: asks', (tester) async {
      await tester.runAsync(() async {
        gh(out, code);
        final repo = await merged();
        final before = await repo.everything();
        await openBranches(tester, repo);
        await deleteWork(tester, onOrigin: true);
        expect(questionText(tester), _prUnknown);
        await answer(tester, force: false);
        expect(await repo.everything(), before);
      });
    });
  }

  testWidgets('both doubts are in one question', (tester) async {
    await tester.runAsync(() async {
      gh('', 1);
      final repo = await GitRemote.withBranches();
      await openBranches(tester, repo);
      await deleteWork(tester, onOrigin: true);
      expect(questionText(tester), '$_prUnknown\n\n$_onlyCopy');
      await answer(tester, force: true);
      await expectBothDeleted(repo);
    });
  });

  testWidgets('an exception while checking does not lock the dialog',
      (tester) async {
    await tester.runAsync(() async {
      final repo = await merged();
      await openBranches(tester, repo);
      Directory(repo.root).renameSync('${repo.root}.away');
      await deleteWork(tester, onOrigin: true);
      expect(forceQuestion, findsNothing);
      expect(shownAsError(tester, 'ProcessException'), isTrue);
      await closeBranchDialog(tester);
    });
  });

  testWidgets('an exception while deleting does not lock the dialog',
      (tester) async {
    await tester.runAsync(() async {
      final repo = await GitRemote.withBranches();
      await openBranches(tester, repo);
      await deleteWork(tester, onOrigin: true);
      Directory(repo.root).renameSync('${repo.root}.away');
      await answer(tester, force: true);
      expect(shownAsError(tester, 'ProcessException'), isTrue);
      await closeBranchDialog(tester);
      expect(await repo.remoteRefs(), contains('refs/heads/work'));
    });
  });
}
