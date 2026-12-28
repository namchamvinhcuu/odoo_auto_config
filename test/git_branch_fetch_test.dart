// Tải danh sách nhánh của origin, trên repo thật. Regression test cho bug B-M9 (clone nông
// bị kéo cả lịch sử của mọi nhánh, refspec riêng của người dùng bị xóa) và B-M11 (fetch
// thất bại bị nuốt, nên mất mạng trông như "đã mới nhất").

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/services/git_branch_service.dart';
import 'package:odoo_auto_config/services/git_service.dart';
import 'package:odoo_auto_config/widgets/git_branch_dialog.dart';
import 'package:path/path.dart' as p;

import 'support/folders.dart';
import 'support/git_dialogs.dart';
import 'support/git_remote.dart';
import 'support/git_repo.dart';

const _all = '+refs/heads/*:refs/remotes/origin/*';
const _onlyMain = '+refs/heads/main:refs/remotes/origin/main';
const _offline = 'Could not update from the remote, so what is shown about it may be '
    'out of date: ';
const _shallow =
    'Shallow clone: other branches of the remote are not listed.';

void main() {
  late GitRepo repo;

  Future<String> one(List<String> args, {String? dir}) async =>
      (await repo.run(args, dir: dir)).trim();

  Future<List<String>> refspecs({String? dir}) async =>
      (await one(['config', '--get-all', 'remote.origin.fetch'], dir: dir))
          .split('\n');

  setUp(() async => repo = await GitRemote.withBranches());

  group('fetchAllBranches', () {
    test('gets new branches and drops the ones that are gone', () async {
      await repo.commitOnRemote('new', {'n': '1\n'});
      await repo.dropOnRemote('dev');
      expect(await GitBranchService.fetchAllBranches(repo.root), isNull);
      final refs = await repo.refs();
      expect(refs, contains('refs/remotes/origin/new'));
      expect(refs, isNot(contains('refs/remotes/origin/dev')));
    });

    test('says why it failed', () async {
      repo.offline();
      expect(await GitBranchService.fetchAllBranches(repo.root),
          contains('does not appear to be a git repository'));
    });

    test('says something when git fails without a word', () async {
      repo.breakGit('fetch', reason: '');
      expect(await GitBranchService.fetchAllBranches(repo.root),
          'git exit code 128');
    });

    for (final refspec in ['+refs/heads/*:refs/heads/*', '+refs/*:refs/*']) {
      for (final what in ['fetchAllBranches', 'checkDelete']) {
        test('$what leaves the branches here alone with $refspec', () async {
          await repo.run(['config', 'remote.origin.fetch', refspec]);
          // `mine` chỉ có ở đây, `dev` có thêm một commit, `work` đổi trên origin.
          await repo.run(['checkout', '-q', '-b', 'mine']);
          await repo.commit({'mine': '1\n'});
          await repo.run(['checkout', '-q', 'dev']);
          await repo.commit({'more': '1\n'});
          await repo.run(['checkout', '-q', 'main']);
          await repo.run(['tag', 'v1']);
          final pushed = await repo.commitOnRemote('work', {'theirs': '1\n'});
          final before = await repo.refs();

          if (what == 'checkDelete') {
            final result = await GitBranchService.checkDelete(repo.root, 'work');
            expect(result.error, isNull);
            expect(result.onlyCopies, 2);
          } else {
            expect(await GitBranchService.fetchAllBranches(repo.root), isNull);
          }
          expect(await repo.refs(),
              before..['refs/remotes/origin/work'] = pushed);
        });
      }
    }

    test('does not get what the user excluded', () async {
      await repo.run(
          ['config', '--add', 'remote.origin.fetch', '^refs/heads/dev']);
      await repo.run(['update-ref', '-d', 'refs/remotes/origin/dev']);
      await repo.commitOnRemote('new', {'n': '1\n'});
      expect(await GitBranchService.fetchAllBranches(repo.root), isNull);
      expect(await repo.refs(),
          allOf(contains('refs/remotes/origin/new'),
              isNot(contains('refs/remotes/origin/dev'))));
      expect(await refspecs(), [_all, '^refs/heads/dev']);
    });

    test('is fine without origin', () async {
      await repo.run(['remote', 'rename', 'origin', 'fork']);
      // Nhiều người có dòng này trong config chung cho mọi repo.
      await repo.run([
        'config', '--file', p.join(repo.temp, 'gitconfig'), //
        'remote.origin.fetch', '+refs/pull/*/head:refs/remotes/origin/pr/*',
      ]);
      repo.takeCommands();
      expect(await GitBranchService.fetchAllBranches(repo.root), isNull);
      expect(repo.takeCommands(), isNot(contains(startsWith('fetch'))));
    });
  });

  group('what origin fetches', () {
    const pulls = '+refs/pull/*/head:refs/pull/*/head';
    const pullsAsBranches = '+refs/pull/*/head:refs/remotes/origin/pr/*';
    const renamed = '+refs/heads/main:refs/remotes/origin/trunk';
    // `backup` dài bằng `origin`, nên không được chỉ cắt theo độ dài.
    const copy = '+refs/heads/main:refs/remotes/backup/main';
    const shortCopy = '+refs/heads/main:refs/remotes/old/main';
    for (final (what, before, after) in [
      ('is left alone when it is everything', [_all], [_all]),
      (
        'is left alone when it is everything, not forced',
        ['refs/heads/*:refs/remotes/origin/*'],
        ['refs/heads/*:refs/remotes/origin/*'],
      ),
      ('is completed after a single-branch clone', [_onlyMain], [_all]),
      (
        'drops what fetches one branch when it is everything already',
        [_onlyMain, _onlyMain, _all, _onlyMain.substring(1)],
        [_all],
      ),
      ('keeps pull requests', [_onlyMain, pulls], [pulls, _all]),
      (
        'keeps pull requests that are listed as origin/pr/*',
        [_onlyMain, pullsAsBranches],
        [pullsAsBranches, _all],
      ),
      (
        'keeps copies outside origin/*',
        [_onlyMain, copy, shortCopy],
        [copy, shortCopy, _all],
      ),
      // Thêm nữa thì có thể mọi lần fetch đều bị git từ chối.
      ('is left alone when a branch gets another name', [renamed], [renamed]),
      (
        'keeps everything next to pull requests',
        [_all, pullsAsBranches],
        [_all, pullsAsBranches],
      ),
    ]) {
      test(what, () async {
        await repo.run(['push', '-q', 'origin', 'work:refs/pull/7/head']);
        await repo.run(['update-ref', '-d', 'refs/remotes/origin/work']);
        await repo.run(['config', '--unset-all', 'remote.origin.fetch']);
        for (final refspec in before) {
          await repo.run(['config', '--add', 'remote.origin.fetch', refspec]);
        }
        // Hai lần, vì lần sau không được thêm nữa.
        for (var i = 0; i < 2; i++) {
          expect(await GitBranchService.fetchAllBranches(repo.root), isNull);
          expect(await refspecs(), after);
        }
        expect((await repo.refs()).containsKey('refs/remotes/origin/work'),
            after.any((r) => r.endsWith('refs/heads/*:refs/remotes/origin/*')));
      });
    }

    test('keeps the other names a branch also has here', () async {
      const from = '+refs/heads/v1.0:refs/remotes/origin/';
      const others = ['${from}v1-0', '${from}v1.0-old'];
      await repo.run(['push', '-q', 'origin', 'work:refs/heads/v1.0']);
      await repo.run(['config', '--unset-all', 'remote.origin.fetch']);
      for (final refspec in ['${from}v1.0', ...others]) {
        await repo.run(['config', '--add', 'remote.origin.fetch', refspec]);
      }
      expect(await GitBranchService.fetchAllBranches(repo.root), isNull);
      expect(await refspecs(),
          [...others, '+refs/h*eads/v1.0:refs/remotes/*origin/v1.0']);
      expect((await repo.refs()).keys, containsAll([
        'refs/remotes/origin/v1.0', 'refs/remotes/origin/v1-0', //
        'refs/remotes/origin/v1.0-old',
      ]));
    });

    for (final args in [
      ['--single-branch'],
      ['--depth', '1'],
    ]) {
      test('stays as it was when git cannot add to it, ${args.first}',
          () async {
        final clone = await repo.cloneOrigin(args);
        GitService.debugOverrideCachedGitPath(
            writeScript(p.join(repo.temp, 'broken', 'git'), '''
[ "\$1 \$2" != 'config --add' ] || exit 4
exec '${repo.git}' "\$@"'''));
        final pushed = await repo.commitOnRemote('main', {'b': '1\n'});
        expect(await GitBranchService.fetchAllBranches(clone), isNull);
        expect(await refspecs(dir: clone), [_onlyMain]);
        expect(await repo.sha('origin/main', dir: clone), pushed);
      });
    }

    test('stays nothing when nothing is configured', () async {
      await repo.run(['config', '--unset-all', 'remote.origin.fetch']);
      expect(await GitBranchService.fetchAllBranches(repo.root), isNull);
      await repo.run(['config', '--get-all', 'remote.origin.fetch'], fails: true);
    });

    test('would be refused by git if a renamed one were completed', () async {
      // Lý do của dòng "gets another name" ở trên.
      await repo.commitOnRemote('trunk', {'t': '1\n'});
      await repo.run(['config', 'remote.origin.fetch', renamed]);
      expect(await GitBranchService.fetchAllBranches(repo.root), isNull);
      await repo.run(['config', '--add', 'remote.origin.fetch', _all]);
      expect(await GitBranchService.fetchAllBranches(repo.root),
          contains('Cannot fetch both'));
    });
  });

  for (final (what, also, listed) in [
    ('as it was cloned', <String>[], ['dev', 'main']),
    ('when everything was added', [_all], ['dev', 'main']),
    // Ở đây refspec cho mọi nhánh không thêm được.
    (
      'next to a branch with another name',
      ['+refs/heads/main:refs/remotes/origin/trunk'],
      ['trunk'],
    ),
  ]) {
    test('a clone of one branch that is gone on origin, $what', () async {
      final clone =
          await repo.cloneOrigin(['--single-branch', '--branch', 'work']);
      await repo.run(['checkout', '-q', '-b', 'mine'], dir: clone);
      for (final refspec in also) {
        await repo.run(['config', '--add', 'remote.origin.fetch', refspec],
            dir: clone);
      }
      await repo.dropOnRemote('work');
      expect(await GitBranchService.fetchAllBranches(clone), isNull);
      expect((await repo.refs(dir: clone)).keys.where((r) => r.contains('/origin/')),
          unorderedEquals(listed.map((b) => 'refs/remotes/origin/$b')));
      final stale = await GitBranchService.findStaleBranches(clone);
      expect(stale.error, isNull);
      expect(stale.branches, [
        (
          name: 'work',
          sha: await repo.sha('refs/heads/work', dir: clone),
          unpushed: 1,
        ),
      ]);
      // Cả lệnh của người dùng, hay của `git pull`.
      await repo.run(['fetch', '-q'], dir: clone);
    });
  }

  group('a depth-1 clone', () {
    late String clone;

    /// `main` có ba commit trên origin; clone chỉ lấy một, rồi origin thêm hai.
    setUp(() async {
      await repo.commit({'a': '2\n'});
      await repo.commit({'a': '3\n'});
      await repo.run(['push', '-q', 'origin', 'main']);
      clone = await repo.cloneOrigin(['--depth', '1']);
      await repo.commitOnRemote('main', {'b': '1\n'});
      await repo.commitOnRemote('main', {'b': '2\n'});
    });

    test('stays shallow and still sees that it is behind', () async {
      expect(await GitBranchService.fetchAllBranches(clone), isNull);
      expect(await one(['rev-parse', '--is-shallow-repository'], dir: clone),
          'true');
      // Commit lúc clone và hai commit mới, không có lịch sử cũ.
      expect(await one(['rev-list', '--count', '--all'], dir: clone), '3');
      expect(await repo.refs(dir: clone),
          isNot(contains('refs/remotes/origin/work')));

      final branches = await GitBranchService.loadBranches(clone);
      expect(branches.behindRemote, 2);
      expect(branches.onlyClonedBranch, isTrue);
      expect(branches.remote, ['main']);
    });

    test('keeps following its branch, with one entry for it', () async {
      for (final behind in [2, 3, 4]) {
        if (behind > 2) await repo.commitOnRemote('main', {'b': '$behind\n'});
        expect(await GitBranchService.fetchAllBranches(clone), isNull);
        expect((await GitBranchService.loadBranches(clone)).behindRemote, behind);
        expect(await refspecs(dir: clone),
            ['+refs/h*eads/main:refs/remotes/*origin/main']);
      }
      final pushed = await repo.commitOnRemote('main', {'b': '5\n'});
      await repo.run(['pull', '-q', '--ff-only'], dir: clone);
      expect(await repo.sha('main', dir: clone), pushed);
    });

    const followsMain = '+refs/h*eads/main:refs/remotes/*origin/main';

    test('gets no second entry when it already has that one', () async {
      await repo.run(['config', '--add', 'remote.origin.fetch', followsMain],
          dir: clone);
      for (var i = 0; i < 3; i++) {
        expect(await GitBranchService.fetchAllBranches(clone), isNull);
        expect(await refspecs(dir: clone), [followsMain]);
      }
    });

    for (final where in ['an included file', 'the global config']) {
      test('gets one entry when the old one stays in $where', () async {
        // `git config --unset-all` chỉ sửa config của chính repo đó.
        await repo.run(['config', '--unset-all', 'remote.origin.fetch'],
            dir: clone);
        final file = p.join(repo.temp,
            where == 'the global config' ? 'gitconfig' : 'included');
        await repo.run(
            ['config', '--file', file, 'remote.origin.fetch', _onlyMain]);
        if (where == 'an included file') {
          await repo.run(['config', 'include.path', file], dir: clone);
        }
        expect(await refspecs(dir: clone), [_onlyMain]);
        for (var i = 0; i < 3; i++) {
          expect(await GitBranchService.fetchAllBranches(clone), isNull);
          expect(await refspecs(dir: clone),
              unorderedEquals([_onlyMain, followsMain]));
        }
        expect((await GitBranchService.loadBranches(clone)).behindRemote, 2);
      });
    }

    test('keeps what it knows when origin cannot be reached', () async {
      final before = await repo.refs(dir: clone);
      repo.offline();
      expect(await GitBranchService.fetchAllBranches(clone),
          contains('does not appear to be a git repository'));
      expect(await repo.refs(dir: clone), before);
    });

    test('of a branch that is gone, next to one that is published', () async {
      const pull = '+refs/pull/7/head:refs/remotes/origin/pr/7';
      await Directory(clone).delete(recursive: true);
      await repo.run(['push', '-q', 'origin', 'work:refs/pull/7/head']);
      await repo.cloneOrigin(['--depth', '1', '--branch', 'work']);
      await repo.run(['config', '--add', 'remote.origin.fetch', pull],
          dir: clone);
      await repo.run(['checkout', '-q', '-b', 'mine'], dir: clone);
      final published = await GitBranchService.publishBranch(clone, 'mine');
      expect(published.success, isTrue);
      await repo.dropOnRemote('work');
      final pushed = await repo.commitOnRemote('mine', {'theirs': '1\n'});

      expect(await GitBranchService.fetchAllBranches(clone), isNull);
      final refs = await repo.refs(dir: clone);
      expect(refs.keys.where((r) => r.contains('/origin/')), unorderedEquals([
        'refs/remotes/origin/mine', 'refs/remotes/origin/pr/7', //
      ]));
      expect(refs['refs/remotes/origin/mine'], pushed);
      // Cả lệnh của người dùng, trước và sau khi nhánh cũ bị xóa ở đây.
      await repo.run(['fetch', '-q'], dir: clone);

      final stale = await GitBranchService.findStaleBranches(clone);
      expect(stale.error, isNull);
      expect(stale.branches.map((b) => b.name), ['work']);
      final result =
          await GitBranchService.deleteBranches(clone, stale.branches);
      expect(result.deleted, ['work']);
      expect(await refspecs(dir: clone), contains(pull));
      await repo.run(['fetch', '-q'], dir: clone);
      expect(await one(['rev-parse', '--is-shallow-repository'], dir: clone),
          'true');
    });

    test('of a branch that is gone, with nothing else to fetch', () async {
      await repo.dropOnRemote('main');
      expect(await GitBranchService.fetchAllBranches(clone), isNull);
      expect(await repo.refs(dir: clone),
          isNot(contains('refs/remotes/origin/main')));
      await repo.run(['fetch', '-q'], dir: clone);
    });

    test('of a branch that is gone says why the rest failed', () async {
      for (final branch in ['dev', 'work']) {
        await repo.run([
          'config', '--add', 'remote.origin.fetch', //
          '+refs/heads/$branch:refs/remotes/origin/same',
        ], dir: clone);
      }
      await repo.dropOnRemote('main');
      expect(await GitBranchService.fetchAllBranches(clone),
          contains('Cannot fetch both'));
    });

    test('of all branches does not say that only one is listed', () async {
      await Directory(clone).delete(recursive: true);
      await repo.cloneOrigin(['--depth', '1', '--no-single-branch']);
      final branches = await GitBranchService.loadBranches(clone);
      expect(branches.onlyClonedBranch, isFalse);
      expect(branches.remote, unorderedEquals(['main', 'dev', 'work']));

      // Cũng vậy khi refspec không có dấu + ở đầu.
      await repo.run(['config', 'remote.origin.fetch', _all.substring(1)],
          dir: clone);
      expect((await GitBranchService.loadBranches(clone)).onlyClonedBranch,
          isFalse);
    });

    test('is not mixed up with a full single-branch clone', () async {
      await Directory(clone).delete(recursive: true);
      await repo.cloneOrigin(['--single-branch']);
      expect((await GitBranchService.loadBranches(clone)).onlyClonedBranch,
          isFalse);
      expect(await GitBranchService.fetchAllBranches(clone), isNull);
      expect((await GitBranchService.loadBranches(clone)).remote,
          unorderedEquals(['main', 'dev', 'work']));
    });
  });

  group('the Branches dialog', () {
    Future<void> open(WidgetTester tester, String path) => openGitDialog(
        tester,
        GitBranchDialog(
          path: path,
          displayName: 'fixture',
          currentBranch: 'main',
          branchColor: (_) => Colors.blue,
          onChanged: (_) {},
          pullDialogBuilder: (name, path, {targetBranch}) =>
              const SizedBox.shrink(),
          commitDialogBuilder: (name, path) => const SizedBox.shrink(),
          prDialogBuilder: (name, path, branch) => const SizedBox.shrink(),
          pruneDialogBuilder: (branches) => const SizedBox.shrink(),
        ));

    testWidgets('shows that the fetch failed, and still the branches',
        (tester) async {
      await tester.runAsync(() async {
        repo.offline();
        await open(tester, repo.root);
        expect(shownAsError(tester, _offline), isTrue);
        expect(find.textContaining('does not appear to be a git repository'),
            findsOneWidget);
        // Cột ở đây và cột của origin.
        expect(find.text('work'), findsNWidgets(2));

        repo.online();
        await tester.tap(find.byIcon(Icons.refresh));
        await gitIdle(tester);
        expect(find.textContaining(_offline), findsNothing);
        await closeBranchDialog(tester);
      });
    });

    testWidgets('has no "Clean stale" while it is loading', (tester) async {
      await tester.runAsync(() async {
        await open(tester, repo.root);
        bool enabled() => tester
            .widget<ButtonStyleButton>(find.ancestor(
                of: find.text('Clean stale'),
                matching: find.bySubtype<ButtonStyleButton>()))
            .enabled;
        expect(enabled(), isTrue);
        await tester.tap(find.byIcon(Icons.refresh));
        await tester.pump();
        expect(enabled(), isFalse);
        await gitIdle(tester);
        expect(enabled(), isTrue);
        await closeBranchDialog(tester);
      });
    });

    testWidgets('has nothing to complain about without origin', (tester) async {
      await tester.runAsync(() async {
        await repo.run(['remote', 'remove', 'origin']);
        await open(tester, repo.root);
        expect(find.text('work'), findsOneWidget);
        expect(find.textContaining(_offline), findsNothing);
        expect(find.text(_shallow), findsNothing);
      });
    });

    testWidgets('says that a shallow clone lists one branch, and "behind"',
        (tester) async {
      await tester.runAsync(() async {
        final clone = await repo.cloneOrigin(['--depth', '1']);
        await repo.commitOnRemote('main', {'b': '1\n'});
        await open(tester, clone);
        expect(find.text(_shallow), findsOneWidget);
        expect(find.text('1 behind'), findsOneWidget);
        expect(find.text('work'), findsNothing);
      });
    });
  });
}
