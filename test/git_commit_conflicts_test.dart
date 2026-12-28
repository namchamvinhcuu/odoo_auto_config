// Commit khi repo đang merge, cherry-pick, rebase hay stash pop dở: không bao giờ
// commit dấu xung đột, hay một file xung đột mà người dùng chưa xem. Repo git thật.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/services/git_commit_service.dart';

import 'support/commit_checks.dart';
import 'support/folders.dart';
import 'support/git_repo.dart';

const _others = ['M  staged', ' M unstaged', '?? untracked'];

/// Các thao tác để lại xung đột.
const _operations = ['merge', 'cherry-pick', 'rebase', 'stash pop'];

/// Repo dừng giữa [operation], mỗi file của [ours] và [theirs] đổi ở hai phía (null =
/// bị xóa). [base] có trong commit đầu.
Future<GitRepo> _stopped(String operation,
    {Map<String, String> base = const {'a': 'base\n'},
    Map<String, String?> ours = const {'a': 'ours\n'},
    Map<String, String?> theirs = const {'a': 'theirs\n'}}) async {
  final repo = await GitRepo.create(
      committed: {'staged': 'v1', 'unstaged': 'v1', ...base});
  void change(Map<String, String?> files) => files.forEach((name, text) =>
      text == null ? repo.delete(name) : repo.write(name, text));

  if (operation == 'stash pop') {
    change(theirs);
    await repo.run(['stash', '-q', '-u']);
  } else {
    await repo.run(['checkout', '-q', '-b', 'other']);
    change(theirs);
    await repo.commit({});
    await repo.run(['checkout', '-q', 'main']);
  }
  change(ours);
  await repo.commit({});
  await repo.run([
    ...operation.split(' '), if (operation != 'stash pop') 'other', //
  ], fails: true);
  return repo;
}

Future<void> _addOthers(GitRepo repo, {bool staged = true}) async {
  fill(repo.root, {
    if (staged) 'staged': 'v2', 'unstaged': 'v2', 'untracked': 'new', //
  });
  if (staged) await repo.run(['add', 'staged']);
}

void main() {
  for (final operation in _operations) {
    group('during a $operation', () {
      test('conflict markers are never committed', () async {
        final repo = await _stopped(operation);
        expect(repo.files()['a'], contains('<<<<<<<'));
        await repo.expectRefused(null, CommitRefusal.conflicts, ['a']);
        await repo.expectRefused(['UU a'], CommitRefusal.conflicts, ['a']);
      });

      test('a resolved file is committed with the rest', () async {
        final repo = await _stopped(operation);
        repo.write('a', 'both\n');
        await _addOthers(repo);
        await repo.expectCommit(null, {
          'a': 'both\n', 'staged': 'v2', 'unstaged': 'v2', 'untracked': 'new', //
        });
        expect(File(repo.path('.git/MERGE_HEAD')).existsSync(), isFalse);
        expect(File(repo.path('.git/CHERRY_PICK_HEAD')).existsSync(), isFalse);
      });

      test('a resolved file that is not ticked: refused', () async {
        final repo = await _stopped(operation);
        repo.write('a', 'both\n');
        await _addOthers(repo, staged: false);
        await repo
            .expectRefused([' M unstaged'], CommitRefusal.conflicts, ['a']);
      });

      test('a resolved file, others unstaged or untracked and not ticked',
          () async {
        final repo = await _stopped(operation);
        repo.write('a', 'both\n');
        await _addOthers(repo, staged: false);
        await repo.expectCommit(['UU a'], {'a': 'both\n'},
            left: _others.skip(1).toList());
        final parents = await repo.run(['log', '-1', '--format=%P']);
        expect(parents.trim().split(' '),
            hasLength(operation == 'merge' ? 2 : 1));
      });

      test('a resolved file, another one staged and not ticked', () async {
        final repo = await _stopped(operation);
        repo.write('a', 'both\n');
        await _addOthers(repo);
        // Git chỉ commit được toàn bộ một merge hay cherry-pick.
        if (operation == 'merge' || operation == 'cherry-pick') {
          await repo.expectRefused(
              ['UU a'], CommitRefusal.partialMerge, ['staged']);
          await repo.expectCommit(
              ['UU a', 'M  staged'], {'a': 'both\n', 'staged': 'v2'},
              left: _others.skip(1).toList());
        } else {
          await repo.expectCommit(['UU a'], {'a': 'both\n'}, left: _others);
        }
      });

      test('a file resolved with git add', () async {
        final repo = await _stopped(operation);
        repo.write('a', 'has <<<<<<< in it\n<<<<<<< on purpose\n');
        await repo.run(['add', 'a']);
        await repo.expectCommit(null, {'a': repo.files()['a']});
      });
    });
  }

  test('a merge with a staged rename: its old name counts as staged too',
      () async {
    final long = 'some text\n' * 8;
    final repo = await _stopped('merge', base: {'a': 'base\n', 'old': long});
    repo.write('a', 'both\n');
    await repo.run(['mv', 'old', 'moved']);
    await repo.expectRefused(
        ['UU a'], CommitRefusal.partialMerge, ['old', 'moved']);
  });

  test('a merge with an unticked rename that is not staged is committed',
      () async {
    final long = 'some text\n' * 8;
    final repo = await _stopped('merge', base: {'a': 'base\n', 'old': long});
    repo.write('a', 'both\n');
    File(repo.path('old')).renameSync(repo.path('moved'));
    await repo.run(['add', '-N', 'moved']);
    await repo.expectCommit(['UU a'], {'a': 'both\n'},
        left: [' R old → moved']);
  });

  test('a file new on both sides', () async {
    final repo = await _stopped('merge', ours: {'n': 'x\n'}, theirs: {'n': 'y\n'});
    await repo.expectRefused(['AA n'], CommitRefusal.conflicts, ['n']);
    repo.write('n', 'xy\n');
    await repo.expectCommit(['AA n'], {'n': 'xy\n'});
  });

  test('deleted on one side: refused until git add or git rm', () async {
    final repo = await _stopped('merge',
        base: {'a': 'base\n', 'b': 'base\n'},
        ours: {'a': 'ours\n', 'b': null},
        theirs: {'a': null, 'b': 'theirs\n'});
    await repo.expectRefused(
        ['UD a', 'DU b'], CommitRefusal.conflicts, ['a', 'b']);
    await repo.run(['rm', '-q', 'a']);
    await repo.run(['add', 'b']);
    await repo.expectCommit(null, {'a': null, 'b': 'theirs\n'});
  });

  test('renamed to two names: refused', () async {
    final long = 'some text\n' * 8;
    final repo = await _stopped('merge',
        base: {'a': long},
        ours: {'a': null, 'x': long},
        theirs: {'a': null, 'y': long});
    await repo.expectRefused(
        ['DD a', 'AU x', 'UA y'], CommitRefusal.conflicts, ['a', 'x', 'y']);
  });

  test('a binary file: refused until git add', () async {
    final repo = await _stopped('merge',
        base: {'a': 'b\x00'}, ours: {'a': 'o\x00'}, theirs: {'a': 't\x00'});
    await repo.expectRefused(['UU a'], CommitRefusal.conflicts, ['a']);
    repo.write('a', 'both\x00');
    await repo.expectRefused(['UU a'], CommitRefusal.conflicts, ['a']);
    await repo.run(['add', 'a']);
    await repo.expectCommit(null, {'a': 'both\x00'});
  });

  // Git giữ bản của mình và không ghi dấu nào: không có gì cho thấy người dùng đã xem.
  for (final attribute in ['-merge', 'binary', 'merge=custom']) {
    test('a text file with the attribute $attribute: refused until git add',
        () async {
      final repo = await _stopped('merge',
          base: {
            '.gitattributes': 'a $attribute\n', 'a': 'base\n', //
            '.git/config': '[core]\nrepositoryformatversion = 0\nbare = false\n'
                '[merge "custom"]\ndriver = false\n',
          },
          theirs: {'a': 'theirs\n', 'n': 'n'});
      expect(repo.files()['a'], 'ours\n');
      await repo
          .expectRefused(['UU a', 'A  n'], CommitRefusal.conflicts, ['a']);
      await repo.expectRefused(null, CommitRefusal.conflicts, ['a']);
      await repo.run(['add', 'a']);
      await repo.expectCommit(null, {'n': 'n'});
    });
  }

  test('a resolved file with an attribute that also merges as text', () async {
    for (final attribute in ['merge', 'merge=text', 'merge=union']) {
      final repo = await _stopped('merge');
      repo.write('.git/info/attributes', 'a $attribute\n');
      await repo.expectRefused(['UU a'], CommitRefusal.conflicts, ['a']);
      repo.write('a', 'both\n');
      await repo.expectCommit(['UU a'], {'a': 'both\n'});
    }
  });

  test('markers of another length (attribute conflict-marker-size)', () async {
    final repo = await _stopped('merge',
        base: {'.gitattributes': 'a conflict-marker-size=5\n', 'a': 'base\n'});
    expect(repo.files()['a'], startsWith('<<<<< HEAD\n'));
    await repo.expectRefused(['UU a'], CommitRefusal.conflicts, ['a']);
  });

  // Git dùng 7 khi số trong attribute nhỏ hơn 1.
  for (final size in [-1, 0]) {
    test('the attribute conflict-marker-size=$size', () async {
      final repo = await _stopped('merge', base: {
        '.gitattributes': 'a conflict-marker-size=$size\n', 'a': 'base\n', //
      });
      expect(repo.files()['a'], startsWith('<<<<<<< HEAD\n'));
      await repo.expectRefused(['UU a'], CommitRefusal.conflicts, ['a']);
      repo.write('a', 'both\n\n > and | too\n');
      await repo.expectCommit(['UU a'], {'a': 'both\n\n > and | too\n'});
    });
  }

  test('markers of the usual length, with an attribute for longer ones',
      () async {
    final repo = await _stopped('merge');
    repo.write('.git/info/attributes', 'a conflict-marker-size=12\n');
    await repo.expectRefused(['UU a'], CommitRefusal.conflicts, ['a']);
  });

  test('every marker counts, with any line ending, wherever it stands',
      () async {
    final repo = await _stopped('merge');
    for (final text in [
      '<<<<<<< HEAD\na\n', 'a\n>>>>>>> other\n', 'a\n||||||| base\nb\n', //
      'a\n>>>>>>> other', 'a\r\n<<<<<<< HEAD\r\n', 'a\n<<<<<<<\nb', '>>>>>>>\r\n',
      '<<<<<<<<<< HEAD\n', '\xe9\n<<<<<<< HEAD\n',
    ]) {
      repo.write('a', text);
      final before = await repo.state();
      final commit = await repo.commitTicked(['UU a']);
      expect(commit.outcome.refusal, CommitRefusal.conflicts, reason: text);
      expect(await repo.state(), before);
    }
  });

  test('text that only looks like a marker is committed', () async {
    final texts = {
      'a': 'Title\n=======\ntext\n', 'b': 'x <<<<<<< y\n  <<<<<<< HEAD\n', //
      'c': '<<<<<< six\n<<<<<<<x\n>>>>\n', 'd': '',
    };
    Map<String, String> all(String text) =>
        {for (final name in texts.keys) name: text};
    final repo = await _stopped('merge',
        base: all('base\n'), ours: all('ours\n'), theirs: all('theirs\n'));
    fill(repo.root, texts);
    await repo.expectCommit([for (final name in texts.keys) 'UU $name'], texts);
  });

  test('something else at the place of the file: refused', () async {
    for (final change in <void Function(GitRepo)>[
      (r) {},
      (r) => r.link('a', 'staged'),
      (r) => r.write('a/f', 'f'),
    ]) {
      final repo = await _stopped('merge');
      repo.delete('a');
      change(repo);
      await repo.expectRefused(['UU a'], CommitRefusal.conflicts, ['a']);
    }
  });

  test('one of two files is resolved: refused, and names only the other',
      () async {
    final repo = await _stopped('merge',
        base: {'a': 'base\n', 'b': 'base\n'},
        ours: {'a': 'ours\n', 'b': 'ours\n'},
        theirs: {'a': 'theirs\n', 'b': 'theirs\n'});
    repo.write('a', 'both\n');
    await repo.expectRefused(
        ['UU a', 'UU b'], CommitRefusal.conflicts, ['b']);
  });
}
