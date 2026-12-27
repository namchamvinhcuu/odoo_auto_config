// Commit thường được push ngay, nên nó phải chứa đúng những gì người dùng đã tick. Mỗi
// test chạy trên repo git thật và đọc nội dung của commit, phần còn staged, và đĩa.
// Xung đột (merge, stash, cherry-pick, rebase) ở `git_commit_conflicts_test.dart`.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/services/git_commit_service.dart';

import 'support/commit_checks.dart';
import 'support/folders.dart';
import 'support/git_repo.dart';

final _long = 'some text\n' * 8;

/// Ba file không được tick: staged, chưa staged, và mới.
const _others = ['M  staged', ' M unstaged', '?? untracked'];

/// Repo có các file dưới đây trong commit đầu, và [_others] nếu [others].
Future<GitRepo> _repo({bool others = false}) async {
  final repo = await GitRepo.create(committed: {
    'k': 'v1', 'old': _long, 'dir/x': 'x', 'staged': 'v1', 'unstaged': 'v1', //
  });
  if (others) await _addOthers(repo);
  return repo;
}

Future<void> _addOthers(GitRepo repo) async {
  fill(repo.root, {'staged': 'v2', 'unstaged': 'v2', 'untracked': 'new'});
  await repo.run(['add', 'staged']);
}

void _move(GitRepo repo, String from, String to) =>
    File(repo.path(from)).renameSync(repo.path(to));

/// Một loại thay đổi: cách tạo ra nó, các dòng để tick, và commit phải có.
typedef _Kind = ({
  Future<void> Function(GitRepo repo) make,
  List<String> rows,
  Map<String, String?> commit,
});

final _kinds = <String, _Kind>{
  'modified': (
    make: (r) async => r.write('k', 'v2'),
    rows: [' M k'],
    commit: {'k': 'v2'},
  ),
  'modified and staged': (
    make: (r) async {
      r.write('k', 'v2');
      await r.run(['add', 'k']);
    },
    rows: ['M  k'],
    commit: {'k': 'v2'},
  ),
  'staged, then modified again': (
    make: (r) async {
      r.write('k', 'v2');
      await r.run(['add', 'k']);
      r.write('k', 'v3');
    },
    rows: ['MM k'],
    commit: {'k': 'v3'},
  ),
  'staged, then deleted': (
    make: (r) async {
      r.write('k', 'v2');
      await r.run(['add', 'k']);
      r.delete('k');
    },
    rows: ['MD k'],
    commit: {'k': null},
  ),
  'new': (
    make: (r) async => r.write('n', 'n'),
    rows: ['?? n'],
    commit: {'n': 'n'},
  ),
  'new folder': (
    make: (r) async => fill(r.root, {'d/f': 'f', 'd/sub/g': 'g'}),
    rows: ['?? d/'],
    commit: {'d/f': 'f', 'd/sub/g': 'g'},
  ),
  'new and staged': (
    make: (r) async {
      r.write('n', 'n');
      await r.run(['add', 'n']);
    },
    rows: ['A  n'],
    commit: {'n': 'n'},
  ),
  'new, staged, then modified': (
    make: (r) async {
      r.write('n', 'n');
      await r.run(['add', 'n']);
      r.write('n', 'n2');
    },
    rows: ['AM n'],
    commit: {'n': 'n2'},
  ),
  'new with intent to add': (
    make: (r) async {
      r.write('n', 'n');
      await r.run(['add', '-N', 'n']);
    },
    rows: [' A n'],
    commit: {'n': 'n'},
  ),
  'deleted': (
    make: (r) async => r.delete('k'),
    rows: [' D k'],
    commit: {'k': null},
  ),
  'deleted and staged': (
    make: (r) => r.run(['rm', '-q', 'k']),
    rows: ['D  k'],
    commit: {'k': null},
  ),
  'renamed': (
    make: (r) => r.run(['mv', 'old', 'moved']),
    rows: ['R  old → moved'],
    commit: {'old': null, 'moved': _long},
  ),
  'renamed, then modified': (
    make: (r) async {
      await r.run(['mv', 'old', 'moved']);
      r.write('moved', '${_long}more\n');
    },
    rows: ['RM old → moved'],
    commit: {'old': null, 'moved': '${_long}more\n'},
  ),
  'renamed, then deleted': (
    make: (r) async {
      await r.run(['mv', 'old', 'moved']);
      r.delete('moved');
    },
    rows: ['RD old → moved'],
    commit: {'old': null},
  ),
  'renamed with intent to add': (
    make: (r) async {
      _move(r, 'old', 'moved');
      await r.run(['add', '-N', 'moved']);
    },
    rows: [' R old → moved'],
    commit: {'old': null, 'moved': _long},
  ),
  'renamed on disk, new name staged': (
    make: (r) async {
      _move(r, 'old', 'moved');
      await r.run(['add', 'moved']);
    },
    rows: [' D old', 'A  moved'],
    commit: {'old': null, 'moved': _long},
  ),
  'renamed on disk, old name staged': (
    make: (r) async {
      _move(r, 'old', 'moved');
      await r.run(['rm', '-q', '--cached', 'old']);
    },
    rows: ['D  old', '?? moved'],
    commit: {'old': null, 'moved': _long},
  ),
  'a link now': (
    make: (r) async {
      r.delete('k');
      r.link('k', 'target');
    },
    rows: [' T k'],
    commit: {'k': '120000 target'},
  ),
  'a link now, staged': (
    make: (r) async {
      r.delete('k');
      r.link('k', 'target');
      await r.run(['add', 'k']);
    },
    rows: ['T  k'],
    commit: {'k': '120000 target'},
  ),
  'executable now': (
    make: (r) async =>
        expect(Process.runSync('chmod', ['755', r.path('k')]).exitCode, 0),
    rows: [' M k'],
    commit: {'k': '100755 v1'},
  ),
  'a folder replaced by a file': (
    make: (r) async {
      Directory(r.path('dir')).deleteSync(recursive: true);
      r.write('dir', 'file');
    },
    rows: [' D dir/x', '?? dir'],
    commit: {'dir/x': null, 'dir': 'file'},
  ),
};

void main() {
  group('kind of change', () {
    _kinds.forEach((name, kind) {
      test('$name: only it is committed, the others stay as they are',
          () async {
        final repo = await _repo(others: true);
        await kind.make(repo);
        await repo.expectCommit(kind.rows, kind.commit, left: _others);
      });

      test('$name: not ticked, it stays as it is', () async {
        final repo = await _repo();
        await kind.make(repo);
        await _addOthers(repo);
        await repo.expectCommit([' M unstaged'], {'unstaged': 'v2'},
            left: [...kind.rows, 'M  staged', '?? untracked']);
      });
    });

    test('everything at once, ticked or without a list', () async {
      for (final all in [true, false]) {
        final repo = await GitRepo.create(committed: {
          'k': 'v1', 'both': 'v1', 'gone': 'v1', 'staged gone': 'v1', //
          'old': _long, 'old2': 'other text\n' * 8, 'type': 't', 'dir/x': 'x',
        });
        fill(repo.root, {
          'both': 'v2', 'added': 'a', 'added gone': 'a', 'added more': 'a', //
        });
        await repo.run(['add', '-A']);
        await repo.run(['rm', '-q', 'staged gone']);
        await repo.run(['mv', 'old', 'moved']);
        for (final name in ['gone', 'type', 'added gone']) {
          repo.delete(name);
        }
        repo.link('type', 'target');
        Directory(repo.path('dir')).deleteSync(recursive: true);
        _move(repo, 'old2', 'moved2');
        await repo.run(['add', '-N', 'moved2']);
        fill(repo.root, {
          'k': 'v2', 'both': 'v3', 'added more': 'b', 'new': 'n', //
          'new dir/f': 'f', 'dir': 'file now',
        });
        final rows = [
          ' M k', 'MM both', ' D gone', 'D  staged gone', 'R  old → moved', //
          ' R old2 → moved2', ' T type', ' D dir/x', '?? dir',
          'A  added', 'AD added gone', 'AM added more', '?? new',
          '?? new dir/',
        ];
        expect((await repo.list()).keys, unorderedEquals(rows));
        await repo.expectCommit(all ? rows : null, {
          'k': 'v2', 'both': 'v3', 'gone': null, 'staged gone': null, //
          'old': null, 'moved': _long, 'old2': null,
          'moved2': 'other text\n' * 8, 'type': '120000 target',
          'dir/x': null, 'dir': 'file now', 'added': 'a', 'added more': 'b', 'new': 'n',
          'new dir/f': 'f',
        });
      }
    });

    test('staged, then deleted before any commit: git finds nothing to commit',
        () async {
      for (final others in [true, false]) {
        final repo = await _repo(others: others);
        repo.write('n', 'n');
        await repo.run(['add', 'n']);
        repo.delete('n');
        final gitFiles = repo.gitFolder();
        final commit = await repo.commitTicked(['AD n']);
        // Git tự nói lý do; dialog báo commit thất bại.
        expect(commit.outcome.refusal, isNull);
        expect(commit.outcome.exitCode, 1);
        expect(commit.log.join('\n'), contains('to commit'));
        expect(await repo.commitCount(), 1);
        expect(await repo.status(), containsAll(others ? _others : []));
        expect(repo.gitFolder().difference(gitFiles), isEmpty);
      }
    });

    test('a copy: only the new file is committed', () async {
      final repo = await _repo();
      await repo.run(['config', 'status.renames', 'copies']);
      fill(repo.root, {'old': '${_long}more\n', 'copy': _long});
      await repo.run(['add', '-A']);
      await repo.expectCommit(['C  old → copy'], {'copy': _long},
          left: ['M  old']);
    });

    test('a staged edit, then renamed on disk with intent to add', () async {
      final repo = await _repo();
      repo.write('old', '${_long}more\n');
      await repo.run(['add', 'old']);
      _move(repo, 'old', 'moved');
      await repo.run(['add', '-N', 'moved']);
      await repo.expectCommit(
          ['M  old', ' R old → moved'], {'old': null, 'moved': '${_long}more\n'});
    });

    test('the same, with another file staged', () async {
      final repo = await _repo(others: true);
      repo.write('old', '${_long}more\n');
      await repo.run(['add', 'old']);
      _move(repo, 'old', 'moved');
      await repo.run(['add', '-N', 'moved']);
      await repo.expectCommit(['M  old', ' R old → moved'],
          {'old': null, 'moved': '${_long}more\n'}, left: _others);
    });
  });

  group('a staged edit and an unstaged rename of the same file, only one ticked:',
      () {
    Future<GitRepo> renamed({required bool others}) async {
      final repo = await _repo(others: others);
      repo.write('old', '${_long}staged\n');
      await repo.run(['add', 'old']);
      _move(repo, 'old', 'moved');
      repo.write('moved', '${_long}staged\nlater\n');
      await repo.run(['add', '-N', 'moved']);
      expect((await repo.list()).keys, containsAll(['M  old', ' R old → moved']));
      return repo;
    }

    test('the edit', () async {
      for (final others in [true, false]) {
        final repo = await renamed(others: others);
        await repo.expectCommit(['M  old'], {'old': '${_long}staged\n'},
            left: [' R old → moved', if (others) ..._others]);
      }
    });

    test('the rename', () async {
      for (final others in [true, false]) {
        final repo = await renamed(others: others);
        await repo.expectCommit([' R old → moved'],
            {'old': null, 'moved': '${_long}staged\nlater\n'},
            left: others ? _others : []);
      }
    });
  });

  // Git không giữ được cả `a` lẫn `a/x` trong một commit, và lặng lẽ xóa bên kia. Chỉ tick
  // bên mới thì không có commit đúng nào: từ chối, và nói những lần xóa nào còn thiếu.
  group('a new file or folder at the place of an unticked deletion:', () {
    Future<void> fileToFolder(GitRepo r) async {
      await r.run(['rm', '-q', 'k']);
      r.write('k/f', 'f');
    }

    Future<void> folderToFile(GitRepo r) async {
      Directory(r.path('dir')).deleteSync(recursive: true);
      r.write('dir', 'file');
    }

    for (final (change, add, tick, deletion, contents) in [
      (folderToFile, false, '?? dir', ' D dir/x', {'dir/x': null, 'dir': 'file'}),
      (folderToFile, true, 'A  dir', 'D  dir/x', {'dir/x': null, 'dir': 'file'}),
      (fileToFolder, false, '?? k/', 'D  k', {'k': null, 'k/f': 'f'}),
      (fileToFolder, true, 'A  k/f', 'D  k', {'k': null, 'k/f': 'f'}),
    ]) {
      test('"$tick" without "$deletion": refused', () async {
        for (final others in [false, true]) {
          final repo = await _repo();
          await change(repo);
          if (add) await repo.run(['add', '-A']);
          if (others) await _addOthers(repo);
          await repo.expectRefused(
              [tick], CommitRefusal.blocked, [deletion.substring(3)]);
        }
      });

      test('"$tick" and "$deletion", both ticked: committed', () async {
        final repo = await _repo();
        await change(repo);
        if (add) await repo.run(['add', '-A']);
        await _addOthers(repo);
        await repo.expectCommit([tick, deletion], contents, left: _others);
      });
    }

    test('names every deletion that is missing, and no other', () async {
      final repo = await GitRepo.create(
          committed: {'d/a': 'a', 'd/sub/b': 'b', 'd/c': 'c', 'dd/x': 'x', 'k': 'k'});
      Directory(repo.path('d')).deleteSync(recursive: true);
      repo.delete('dd/x');
      repo.delete('k');
      repo.write('d', 'file');
      await repo.expectRefused(
          ['?? d', ' D d/c'], CommitRefusal.blocked, ['d/a', 'd/sub/b']);
    });

    test('a deletion inside a ticked new folder is not in its way', () async {
      final repo = await GitRepo.create(committed: {'d/f': 'f', 'd2': 'x'});
      await repo.run(['rm', '-q', 'd/f', 'd2']);
      fill(repo.root, {'d/new': 'n', 'd2/new': 'n'});
      expect((await repo.list()).keys,
          unorderedEquals(['D  d/f', 'D  d2', '?? d/', '?? d2/']));
      await repo.expectRefused(
          ['?? d/', '?? d2/'], CommitRefusal.blocked, ['d2']);
      await repo.expectCommit(['?? d/', '?? d2/', 'D  d2'],
          {'d/new': 'n', 'd2': null, 'd2/new': 'n'},
          left: ['D  d/f'], leftOut: ['d/f']);
    });

    // Git chỉ liệt kê `q/`: thứ chiếm chỗ nằm bên trong nó.
    for (final (what, deleted, file) in [
      ('a file', 'q/w/x', 'q/w'),
      ('a folder', 'q/w', 'q/w/n'),
    ]) {
      Future<GitRepo> clash({required bool others}) async {
        final repo =
            await GitRepo.create(committed: {deleted: 'x', 'staged': 'v1', 'unstaged': 'v1'});
        await repo.run(['rm', '-q', deleted]);
        repo.write(file, 'new');
        if (others) await _addOthers(repo);
        expect((await repo.list()).keys, containsAll(['D  $deleted', '?? q/']));
        return repo;
      }

      test('$what inside a ticked new folder has the place: refused', () async {
        for (final others in [false, true]) {
          final repo = await clash(others: others);
          await repo.expectRefused(['?? q/'], CommitRefusal.blocked, [deleted]);
        }
      });

      test('$what inside a ticked new folder, the deletion ticked too: committed',
          () async {
        final repo = await clash(others: true);
        await repo.expectCommit(
            ['?? q/', 'D  $deleted'], {deleted: null, file: 'new'},
            left: _others);
      });
    }

    test('a clash inside an unticked new folder does not matter', () async {
      final repo = await GitRepo.create(committed: {'q/w/x': 'x'});
      await repo.run(['rm', '-q', 'q/w/x']);
      fill(repo.root, {'q/w': 'new', 'd/n': 'n'});
      await repo.expectCommit(['?? d/'], {'d/n': 'n'},
          left: ['D  q/w/x', '?? q/']);
    });

    test('an ignored file inside a ticked new folder is not in the way',
        () async {
      final repo = await GitRepo.create(committed: {'q/w/x': 'x'});
      await repo.run(['rm', '-q', 'q/w/x']);
      fill(repo.root, {'.git/info/exclude': 'q/w\n', 'q/w': 'w', 'q/n': 'n'});
      await repo.expectCommit(['?? q/'], {'q/n': 'n'},
          left: ['D  q/w/x'], leftOut: ['q/w/x']);
    });

    test('a ticked deletion needs no place, whatever was staged there', () async {
      final repo = await _repo();
      await fileToFolder(repo);
      await repo.run(['add', '-A']);
      repo.delete('k/f');
      await repo.expectCommit(['D  k'], {'k': null},
          left: ['AD k/f'], leftOut: ['k/f']);
    });

    test('the deletion is the old name of an unticked rename: refused',
        () async {
      final repo = await GitRepo.create(committed: {'d/x': _long});
      await repo.run(['mv', 'd/x', 'moved']);
      Directory(repo.path('d')).deleteSync();
      repo.write('d', 'file');
      expect((await repo.list()).keys, containsAll(['R  d/x → moved', '?? d']));
      await repo.expectRefused(['?? d'], CommitRefusal.blocked, ['d/x']);
    });
  });

  // Thứ đang nằm ở chỗ của file đã xóa không phải là thứ người dùng đã tick.
  group('a ticked deletion with something else at its place', () {
    test('the same file, ignored now: its content is never committed',
        () async {
      for (final others in [true, false]) {
        final repo = await GitRepo.create(
            committed: {'secret.env': 'old', 'staged': 'v1', 'unstaged': 'v1'});
        await repo.commit({'.gitignore': '*.env\n'});
        await repo.run(['rm', '-q', '--cached', 'secret.env']);
        if (others) await _addOthers(repo);
        repo.write('secret.env', 'edited later');
        await repo.expectCommit(['D  secret.env'], {'secret.env': null},
            left: others ? _others : []);
      }
    });

    test('an ignored file at the old name of a rename', () async {
      final repo = await _repo(others: true);
      await repo.run(['mv', 'old', 'moved']);
      fill(repo.root, {'.git/info/exclude': 'old\n', 'old': 'build output'});
      await repo.expectCommit(
          ['R  old → moved'], {'old': null, 'moved': _long}, left: _others);
    });

    test('a folder: with ticks only the deletion is committed', () async {
      for (final others in [true, false]) {
        final repo = await _repo(others: others);
        repo.delete('k');
        repo.write('k/f', 'f');
        await repo.expectCommit([' D k'], {'k': null},
            left: ['?? k/', if (others) ..._others], leftOut: ['k/']);
      }
    });

    test('a folder, without a list: both are committed', () async {
      final repo = await _repo();
      repo.delete('k');
      repo.write('k/f', 'f');
      await repo.expectCommit(null, {'k': null, 'k/f': 'f'});
    });

    test('a folder, everything staged', () async {
      final repo = await _repo();
      repo.delete('k');
      repo.write('k/f', 'f');
      await repo.run(['add', '-A']);
      await repo.expectCommit(['D  k'], {'k': null},
          left: ['A  k/f'], leftOut: ['k/f']);
    });

    test('the same file, behind a link that replaced its folder', () async {
      for (final rows in [
        [' D dir/x'],
        [' D dir/x', '?? dir'],
      ]) {
        final repo = await _repo(others: true);
        final moved = '${repo.temp}/moved';
        Directory(repo.path('dir')).renameSync(moved);
        repo.link('dir', moved);
        final both = rows.length == 2;
        await repo.expectCommit(
            rows, {'dir/x': null, if (both) 'dir': '120000 $moved'},
            left: [if (!both) '?? dir', ..._others]);
      }
    });

    test('the same, with nothing else staged', () async {
      final repo = await _repo();
      final moved = '${repo.temp}/moved';
      Directory(repo.path('dir')).renameSync(moved);
      repo.link('dir', moved);
      await repo.expectCommit(
          null, {'dir/x': null, 'dir': '120000 $moved'});
    });

    test('the renamed file, when only the case changes', () async {
      for (final others in [true, false]) {
        final repo = await _repo(others: others);
        if (!File(repo.path('OLD')).existsSync()) {
          markTestSkipped('ổ đĩa phân biệt hoa thường');
          return;
        }
        await repo.run(['mv', 'old', 'OLD']);
        await repo.expectCommit(
            ['R  old → OLD'], {'old': null, 'OLD': _long},
            left: others ? _others : []);
      }
    });

    test('a new file', () async {
      for (final others in [true, false]) {
        final left = others ? _others : <String>[];
        final repo = await _repo(others: others);
        await repo.run(['rm', '-q', 'k']);
        repo.write('k', 'new');
        await repo.expectCommit(['D  k'], {'k': null},
            left: ['?? k', ...left], leftOut: ['k']);
        await repo.expectCommit(['?? k'], {'k': 'new'}, left: left);
      }
    });

    test('a new file, both ticked', () async {
      final repo = await _repo(others: true);
      await repo.run(['rm', '-q', 'k']);
      repo.write('k', 'new');
      await repo.expectCommit(['D  k', '?? k'], {'k': 'new'}, left: _others);
    });

    test('a new file at the old name of a rename', () async {
      const rename = 'R  old → moved';
      for (final (rows, contents, left) in [
        ([rename], {'old': null, 'moved': _long}, ['?? old']),
        ([rename, '?? old'], {'old': 'new', 'moved': _long}, <String>[]),
        (['?? old'], {'old': 'new'}, ['A  moved']),
      ]) {
        final repo = await _repo(others: true);
        await repo.run(['mv', 'old', 'moved']);
        repo.write('old', 'new');
        await repo.expectCommit(rows, contents,
            left: [...left, ..._others],
            leftOut: [if (left.contains('?? old')) 'old']);
      }
    });
  });

  test('tracked files in an ignored folder are committed', () async {
    for (final others in [true, false]) {
      final repo = await _repo();
      await repo.commit({'.gitignore': 'dir/\nbuild/\n'});
      fill(repo.root, {'dir/x': 'x2', 'build/n': 'n', 'build/m': 'm'});
      await repo.run(['add', '-f', 'build/n', 'build/m']);
      repo.write('build/m', 'm2');
      if (others) await _addOthers(repo);
      await repo.expectCommit(
          others ? [' M dir/x', 'A  build/n', 'AM build/m'] : null,
          {'dir/x': 'x2', 'build/n': 'n', 'build/m': 'm2'},
          left: others ? _others : []);
    }
  });

  group('a ticked new folder', () {
    test('does not bring along an unticked staged deletion in it', () async {
      final repo = await _repo();
      await repo.run(['rm', '-q', 'dir/x']);
      repo.write('dir/new', 'n');
      expect((await repo.list()).keys, ['D  dir/x', '?? dir/']);
      await repo.expectCommit(['?? dir/'], {'dir/new': 'n'},
          left: ['D  dir/x'], leftOut: ['dir/x']);
    });

    test('does not bring along the old side of an unticked rename', () async {
      final repo = await GitRepo.create(committed: {'dir/x': _long, 'k': 'k'});
      await repo.run(['mv', 'dir/x', 'moved']);
      repo.write('dir/new', 'n');
      expect((await repo.list()).keys, ['R  dir/x → moved', '?? dir/']);
      await repo.expectCommit(['?? dir/'], {'dir/new': 'n'},
          left: ['R  dir/x → moved']);
    });

    test('leaves its ignored files alone', () async {
      final repo = await _repo(others: true);
      fill(repo.root, {'.git/info/exclude': '*.log\n', 'd/f': 'f', 'd/x.log': 'x'});
      await repo.expectCommit(['?? d/'], {'d/f': 'f'}, left: _others);
    });
  });

  group('the first commit', () {
    Future<GitRepo> empty() async {
      final repo = await GitRepo.create();
      fill(repo.root, {'a': 'a', 'b': 'b', 'c': 'c'});
      await repo.run(['add', 'b']);
      return repo;
    }

    test('of one file, with another one staged', () async {
      final repo = await empty();
      await repo.expectCommit(['?? a'], {'a': 'a'}, left: ['A  b', '?? c']);
    });

    test('of everything', () async {
      final repo = await empty();
      await repo.expectCommit(null, {'a': 'a', 'b': 'b', 'c': 'c'});
    });
  });

  test('a project in a subfolder: paths count from the top of the repo',
      () async {
    final repo = await GitRepo.create(
        committed: {'app/f': 'v1', 'f': 'v1', 'app/s': 'v1', 's': 'v1'});
    fill(repo.root, {'app/f': 'v2', 'f': 'v2', 'app/s': 'v2', 's': 'v2'});
    await repo.run(['add', 'app/s', 's']);
    await repo.expectCommit([' M f', 'M  app/s'], {'f': 'v2', 'app/s': 'v2'},
        left: [' M app/f', 'M  s'], dir: repo.path('app'));
    await repo.expectCommit(null, {'app/f': 'v2', 's': 'v2'},
        dir: repo.path('app'));
  });

  group('names', () {
    const names = [
      'two words', ' space at both ends ', 'tài liệu.txt', "it's", '"q"', //
      'new\nline', '[x]', '*', '?', ':y', ':(top)y', ':!y', '!y', '-f', '--', //
      r'back\slash', r'$HOME', '%PATH%', 'R&D', 'a;b', '#c',
    ];
    // File mà các tên trên sẽ kéo theo nếu bị hiểu là pattern.
    const plain = ['x', 'y', 'f', 'z'];

    test('are taken literally, new and changed', () async {
      final repo = await GitRepo.create(committed: {
        for (final name in [...names, ...plain]) 'old/$name': 'v1',
        'k': 'v1',
      });
      fill(repo.root, {
        for (final name in [...names, ...plain]) ...{'old/$name': 'v2', name: 'n'},
        'k': 'v2',
      });
      await repo.run(['add', 'k', ...plain, 'old/x']);
      await repo.expectCommit([
        for (final name in names) ...[' M old/$name', '?? $name'],
      ], {
        for (final name in names) ...{'old/$name': 'v2', name: 'n'},
      }, left: [
        'M  k', 'M  old/x', //
        for (final name in plain) 'A  $name',
        for (final name in plain)
          if (name != 'x') ' M old/$name',
      ]);
    });

    test('are taken literally when deleted', () async {
      final repo = await GitRepo.create(
          committed: {for (final name in [...names, ...plain]) name: 'v1'});
      for (final name in [...names, ...plain]) {
        repo.delete(name);
      }
      await repo.expectCommit([for (final name in names) ' D $name'],
          {for (final name in names) name: null},
          left: [for (final name in plain) ' D $name']);
    });

    test('3000 files, more than fits on a command line', () async {
      final folder = List.filled(4, 'a' * 100).join('/');
      final names = [for (var i = 0; i < 3000; i++) '$folder/$i'];
      final repo = await GitRepo.create(committed: {'$folder/k': 'k', 'b': 'b'});
      fill(repo.root, {for (final name in names) name: 'x', 'b': 'b2'});
      await repo.run(['add', 'b']);
      final rows = await repo.list();
      final watch = Stopwatch()..start();
      final commit = await repo.commitTicked(
          [for (final row in rows.keys) if (row != 'M  b') row], from: rows);
      expect(watch.elapsed, lessThan(const Duration(seconds: 5)));
      expect(commit.outcome.committed, isTrue, reason: '${commit.log.take(5)}');
      final committed = await repo
          .run(['show', '--name-only', '--format=', '-z', 'HEAD']);
      expect(committed.split('\x00').where((n) => n.isNotEmpty),
          unorderedEquals(names));
      expect(await repo.status(), ['M  b']);
      // Đọc hết những gì git in ra trước khi trả lời.
      expect(commit.log.where((l) => l.startsWith(' create mode')),
          hasLength(3000));
    });
  });

  group('a list that is older than the repo:', () {
    test('a file staged in the meantime is committed only when ticked',
        () async {
      final repo = await _repo();
      fill(repo.root, {'k': 'v2', 'staged': 'v2', 'n': 'n'});
      final list = await repo.list();
      await repo.run(['add', '-A']);
      await repo.expectCommit([' M k', '?? n'], {'k': 'v2', 'n': 'n'},
          from: list, left: ['M  staged']);
    });

    test('a part of a ticked folder is staged in the meantime', () async {
      final repo = await _repo(others: true);
      fill(repo.root, {'d/f': 'f', 'd/g': 'g', 'd2/h': 'h'});
      final list = await repo.list();
      await repo.run(['add', 'd/f', 'd2']);
      await repo.expectCommit(['?? d/'], {'d/f': 'f', 'd/g': 'g'},
          from: list, left: ['A  d2/h', ..._others]);
    });

    test('a rename becomes a deletion and a new file', () async {
      final repo = await _repo(others: true);
      await repo.run(['mv', 'old', 'moved']);
      final list = await repo.list();
      await repo.run(['reset', '-q', 'moved']);
      await repo.expectCommit(
          ['R  old → moved'], {'old': null, 'moved': _long},
          from: list, left: _others);
    });

    test('a deletion and a new file become a rename', () async {
      final repo = await _repo(others: true);
      _move(repo, 'old', 'moved');
      final list = await repo.list();
      await repo.run(['add', '-A', 'old', 'moved']);
      await repo.expectCommit(['?? moved'], {'moved': _long},
          from: list, left: ['D  old', ..._others]);
    });

    test('a renamed file is renamed again: refused', () async {
      final repo = await _repo();
      repo.write('k', 'v2');
      await repo.run(['mv', 'old', 'moved']);
      final list = await repo.list();
      await repo.run(['mv', 'moved', 'again']);
      await repo.expectRefused([' M k', 'R  old → moved'],
          CommitRefusal.outdated, ['moved'],
          from: list);
    });

    test('ticked files that vanished or were committed elsewhere: refused',
        () async {
      final repo = await _repo();
      fill(repo.root, {'k': 'v2', 'old': 'v2', 'n': 'n', 'd/f': 'f'});
      final list = await repo.list();
      repo.delete('n');
      Directory(repo.path('d')).deleteSync(recursive: true);
      await repo.run(['commit', '-q', '-m', 'elsewhere', 'old']);
      await repo.expectRefused(
          [' M k', '?? n', '?? d/', ' M old'], CommitRefusal.outdated,
          ['n', 'd/', 'old'], from: list);
      await repo.expectCommit([' M k'], {'k': 'v2'}, from: list);
    });

    test('a new file appears where a ticked staged deletion was', () async {
      final repo = await _repo();
      await repo.run(['rm', '-q', 'k']);
      final list = await repo.list();
      repo.write('k', 'new');
      await repo.expectCommit(['D  k'], {'k': null},
          from: list, left: ['?? k'], leftOut: ['k']);
    });

    test('a ticked deletion became a staged one and a new file: only the '
        'deletion is committed', () async {
      final repo = await _repo();
      repo.delete('k');
      final list = await repo.list();
      await repo.run(['rm', '-q', '--cached', 'k']);
      repo.write('k', 'new');
      await repo.expectCommit([' D k'], {'k': null},
          from: list, left: ['?? k'], leftOut: ['k']);
    });

    test('a ticked edit whose file is deleted or renamed now: refused', () async {
      for (final change in <Future<void> Function(GitRepo)>[
        (r) async => r.delete('old'),
        (r) => r.run(['rm', '-q', '-f', 'old']),
        (r) => r.run(['mv', 'old', 'moved']),
        (r) async {
          _move(r, 'old', 'moved');
          await r.run(['add', '-N', 'moved']);
        },
      ]) {
        final repo = await _repo(others: true);
        fill(repo.root, {'k': 'v2', 'old': '${_long}more\n'});
        final list = await repo.list();
        await change(repo);
        await repo.expectRefused(
            [' M k', ' M old'], CommitRefusal.outdated, ['old'], from: list);
      }
    });

    test('a ticked deletion whose file is back: refused', () async {
      for (final text in ['other', 'v1']) {
        final repo = await _repo(others: true);
        repo.delete('k');
        repo.write('old', 'v2');
        final list = await repo.list();
        repo.write('k', text);
        await repo.expectRefused(
            [' D k', ' M old'], CommitRefusal.outdated, ['k'], from: list);
      }
    });

    test('a new file is gone, and only a ticked deletion of its name or in its '
        'folder is left: refused', () async {
      final repo = await _repo();
      await repo.run(['rm', '-q', 'k', 'dir/x']);
      fill(repo.root, {'k': 'new', 'dir/new': 'n'});
      final list = await repo.list();
      repo.delete('k');
      repo.delete('dir/new');
      await repo.expectRefused(['D  k', '?? k', 'D  dir/x', '?? dir/'],
          CommitRefusal.outdated, ['k', 'dir/'], from: list);
    });

    test('an unstaged rename becomes a deletion and a new file', () async {
      for (final others in [true, false]) {
        final repo = await _repo(others: others);
        _move(repo, 'old', 'moved');
        await repo.run(['add', '-N', 'moved']);
        final list = await repo.list();
        await repo.run(['reset', '-q', 'moved']);
        expect((await repo.list()).keys, containsAll([' D old', '?? moved']));
        await repo.expectCommit(
            [' R old → moved'], {'old': null, 'moved': _long},
            from: list, left: others ? _others : []);
      }
    });
  });

  test('nothing ticked, or nothing changed: there is nothing to commit',
      () async {
    final repo = await _repo();
    await repo.expectRefused(null, CommitRefusal.nothing, []);
    await _addOthers(repo);
    await repo.expectRefused([], CommitRefusal.nothing, []);
  });

  group('a git repo inside', () {
    /// Một repo ở [name], có một commit nếu [commit].
    Future<void> clone(GitRepo repo, String name, {bool commit = true}) async {
      repo.write('$name/f', 'f');
      await repo.run(['init', '-q', name]);
      if (commit) await repo.commit({}, dir: repo.path(name));
    }

    test('a tracked submodule with changes only inside it stays as it is',
        () async {
      final repo = await _repo();
      await clone(repo, 'sub');
      await repo.commit({});
      fill(repo.root, {'k': 'v2', 'sub/f': 'v2'});
      await repo.expectCommit([' M k', ' M sub'], {'k': 'v2'},
          left: [' M sub'], leftOut: ['sub']);
    });

    test('is left out, wherever it is, and the rest is committed', () async {
      for (final others in [false, true]) {
        final repo = await _repo(others: others);
        fill(repo.root, {'k': 'v2', 'd/f': 'f', 'e/f': 'f'});
        await clone(repo, 'clone');
        await clone(repo, 'empty', commit: false);
        await clone(repo, 'd/deep/clone');
        await repo.run(['worktree', 'add', '-q', '--detach', 'worktree']);
        const nested = ['clone/', 'd/', 'empty/', 'worktree/'];
        await repo.expectCommit(
            [' M k', '?? e/', for (final name in nested) '?? $name'],
            {'k': 'v2', 'e/f': 'f'},
            nested: nested,
            left: [for (final name in nested) '?? $name', if (others) ..._others]);
      }
    });

    test('ticked alone: nothing is committed', () async {
      final repo = await _repo(others: true);
      await clone(repo, 'clone');
      await repo.expectRefused(['?? clone/'], CommitRefusal.nothing, [],
          nested: ['clone/']);
    });

    test('in an ignored folder of a new folder: the new folder is committed',
        () async {
      final repo = await _repo(others: true);
      fill(repo.root, {'.git/info/exclude': 'venv/\n', 'd/f': 'f'});
      await clone(repo, 'd/venv/src/clone');
      await repo.expectCommit(['?? d/'], {'d/f': 'f'}, left: _others);
    });

    test('a new file whose name is the start of its name is committed',
        () async {
      final repo = await _repo();
      fill(repo.root, {'app': 'x'});
      await clone(repo, 'app-clone');
      await repo.expectCommit(null, {'app': 'x'},
          nested: ['app-clone/'], left: ['?? app-clone/']);
    });

    test('at the place of a tracked file or link is not committed', () async {
      final repo = await _repo();
      repo.link('link', 'elsewhere');
      await repo.commit({});
      Link(repo.path('link')).deleteSync();
      repo.delete('k');
      await clone(repo, 'link');
      await clone(repo, 'k');
      repo.write('n', 'n');
      await repo.expectCommit(null, {'n': 'n'},
          nested: ['k', 'link'], left: [' T k', ' T link']);
    });

    test('at the place of a file with a staged edit: that edit is not committed '
        'either', () async {
      final repo = await _repo();
      fill(repo.root, {'k': 'v2', 'old': 'v2'});
      await repo.run(['add', 'k']);
      repo.delete('k');
      await clone(repo, 'k');
      await repo.expectCommit(['MT k', ' M old'], {'old': 'v2'},
          nested: ['k'], left: ['MT k']);
    });

    test('below the place of a deleted file, without a list', () async {
      final repo = await _repo();
      repo.delete('k');
      await clone(repo, 'k/clone');
      await clone(repo, 'clone');
      await repo.expectCommit(null, {'k': null},
          nested: ['clone/', 'k/'], left: ['?? clone/', '?? k/']);
    });

    test('is not a file in place of a link, or a link to a folder', () async {
      final repo = await _repo();
      repo.link('link', 'dir');
      await repo.commit({});
      Link(repo.path('link')).deleteSync();
      repo.write('link', 'file');
      repo.delete('k');
      repo.link('k', 'dir');
      await repo.expectCommit([' T link', ' T k'],
          {'link': 'file', 'k': '120000 dir'});
    });

    test('a tracked submodule is committed as usual', () async {
      final repo = await _repo(others: true);
      await clone(repo, 'sub');
      await repo.run(['add', 'sub']);
      await repo.run(['commit', '-q', '-m', 'sub', 'sub']);
      await repo.commit({'f': 'v2'}, dir: repo.path('sub'));
      await repo.expectCommit([' M sub'], {'sub': '160000'}, left: _others);
    });
  });

  group('a commit that fails', () {
    void hook(GitRepo repo, String name, String body) =>
        writeScript(repo.path('.git/hooks/$name'), body);

    test('in a hook: shows both outputs of the hook', () async {
      final repo = await _repo(others: true);
      repo.write('k', 'v2');
      hook(repo, 'pre-commit', 'echo "bad style"; echo "line 3" >&2; exit 3');
      final gitFiles = repo.gitFolder();
      final commit = await repo.commitTicked([' M k']);
      expect(commit.outcome.refusal, isNull);
      expect(commit.outcome.exitCode, 1);
      expect(commit.outcome.committed, isFalse);
      expect(commit.log, unorderedEquals(['bad style', 'line 3']));
      expect(await repo.commitCount(), 1);
      expect(repo.gitFolder().difference(gitFiles), isEmpty);
      File(repo.path('.git/hooks/pre-commit')).deleteSync();
      await repo.expectCommit([(await repo.list()).keys.first], {'k': 'v2'},
          left: _others);
    });

    test('without a name and email', () async {
      final repo = await _repo();
      repo.write('k', 'v2');
      fill(repo.temp, {'gitconfig': '[user]\nuseConfigOnly = true\n'});
      final commit = await repo.commitTicked(null);
      expect(commit.outcome.exitCode, 128);
      expect(commit.log.join('\n'), contains('user.email'));
      expect(await repo.commitCount(), 1);
    });

    test('while another git holds the index', () async {
      final repo = await _repo();
      repo.write('k', 'v2');
      await repo.run(['rm', '-q', 'old']);
      final before = await repo.state();
      repo.write('.git/index.lock', '');
      for (final row in [' M k', 'D  old']) {
        final commit = await repo.commitTicked([row]);
        expect(commit.outcome.exitCode, 128);
        expect(commit.log.join('\n'), contains('index.lock'));
      }
      repo.delete('.git/index.lock');
      expect(await repo.state(), before);
    });

    test('a file that cannot be read stops it, and nothing is committed',
        () async {
      final repo = await _repo();
      fill(repo.root, {'k': 'v2', 'n': 'n'});
      Process.runSync('chmod', ['000', repo.path('n')]);
      final commit = await repo.commitTicked(null);
      expect(commit.outcome.exitCode, 128);
      expect(commit.log.join('\n'), contains('n'));
      expect(await repo.commitCount(), 1);
    });

    test('in a folder that is not a repo', () async {
      final repo = await _repo();
      final commit = await repo.commitTicked(null, dir: repo.temp);
      expect(commit.outcome.exitCode, 128);
      expect(commit.log, [contains('not a git repository')]);
    });

    test('a hook that leaves a program running does not hold up the app',
        () async {
      final repo = await _repo();
      repo.write('k', 'v2');
      hook(repo, 'post-commit', 'echo "from the hook"; sleep 7 &');
      final watch = Stopwatch()..start();
      final commit = await repo.commitTicked(null);
      expect(watch.elapsed, lessThan(const Duration(seconds: 5)));
      expect(commit.outcome.committed, isTrue);
      expect(commit.log, contains('from the hook'));
    });
  });

  test('the message arrives unchanged', () async {
    final repo = await _repo();
    var count = 0;
    for (final message in [
      '#12 fix', '-m', '--amend', 'a "quoted" \'word\'', //
      r'R&D 100% %PATH% $HOME `id` $(id) ; | > x \n', 'tiếng Việt 한국어',
      'title\n\n- first\n- second\n# not a comment',
    ]) {
      repo.write('k', 'edit ${count++}');
      final commit = await repo.commitTicked(null, message: message);
      expect(commit.outcome.committed, isTrue, reason: commit.log.join('\n'));
      expect(await repo.run(['log', '-1', '--format=%B']), '$message\n\n');
    }
  });
}
