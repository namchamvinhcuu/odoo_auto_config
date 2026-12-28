// Discard xóa file của người dùng, không lấy lại được. Mỗi test chạy trên repo git
// thật và so từng byte còn lại trên đĩa, không chỉ lời báo cáo của service.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/services/git_discard_service.dart';
import 'package:odoo_auto_config/services/git_service.dart';
import 'package:odoo_auto_config/services/git_status_parser.dart';

import 'support/folders.dart';
import 'support/git_repo.dart';

String _text(String word) => '$word\n' * 8;

/// Các thay đổi đang có mà người dùng chọn, ghi như `git status`: `XY path`. Test đỏ
/// nếu git không báo đúng như vậy.
Future<GitStatus> _pick(GitRepo repo, List<String> selected) async {
  final status = await GitStatusParser.load(repo.root);
  final byLine = {for (final c in status.changes) '${c.code} ${c.path}': c};
  expect(byLine.keys, containsAll(selected));
  return (
    root: status.root,
    changes: [for (final line in selected) byLine[line]!],
    error: null,
  );
}

Future<DiscardOutcome> _discard(GitRepo repo, List<String> selected) async {
  final status = await _pick(repo, selected);
  return GitDiscardService.discard(root: status.root, items: status.changes);
}

void _expectOutcome(DiscardOutcome outcome,
    {List<String> restored = const [],
    List<String> deleted = const [],
    List<String> kept = const [],
    List<Object> errors = const []}) {
  expect(outcome.errors, unorderedMatches(errors));
  expect(outcome.restored, unorderedEquals(restored), reason: 'restored');
  expect(outcome.deleted, unorderedEquals(deleted), reason: 'deleted');
  expect(outcome.kept, unorderedEquals(kept), reason: 'kept');
}

/// Discard [selected] phải từ chối với [message], và không gì được đổi.
Future<void> _expectRefused(
    GitRepo repo, List<String> selected, String message) async {
  final before = await repo.state();
  final outcome = await _discard(repo, selected);
  expect(await repo.state(), before, reason: 'phải còn nguyên');
  _expectOutcome(outcome, errors: [contains(message)]);
}

/// Chọn hết: [entries] phải là toàn bộ `git status`, ghi `XY path` hay
/// `XY cũ → mới`.
Future<DiscardOutcome> _discardAll(GitRepo repo, List<String> entries) async {
  final status = await GitStatusParser.load(repo.root);
  expect([for (final c in status.changes) '${c.code} ${c.label}'],
      unorderedEquals(entries));
  return GitDiscardService.discard(root: status.root, items: status.changes);
}

/// `git mv` có thể để lại thư mục rỗng.
void _removeEmpty(GitRepo repo, String name) {
  final dir = Directory(repo.path(name));
  if (dir.existsSync()) dir.deleteSync();
}

void main() {
  group('in the last commit', () {
    test('every kind of change goes back to the committed bytes', () async {
      final names = ['m', 'mm', 'd', 'ds', 'md', 't', 'deep/er/f'];
      final repo = await GitRepo.create(
          committed: {for (final n in names) n: 'committed $n \x00\xff\r\n'});
      final committed = repo.files();
      fill(repo.root, {'mm': 'staged', 'md': 'staged'});
      await repo.run(['add', 'mm', 'md']);
      fill(repo.root, {'m': 'edited', 'mm': 'edited'});
      ['d', 'md', 't'].forEach(repo.delete);
      repo.link('t', 'm');
      Directory(repo.path('deep')).deleteSync(recursive: true);
      await repo.run(['rm', '-q', 'ds']);

      final outcome = await _discard(repo,
          [' M m', 'MM mm', ' D d', 'D  ds', 'MD md', ' T t', ' D deep/er/f']);

      expect(repo.files(), committed);
      expect(await repo.status(), isEmpty);
      _expectOutcome(outcome, restored: names);
    });

    test('a change that was not selected stays', () async {
      final repo = await GitRepo.create(committed: {'a': 'a', 'b': 'b'});
      fill(repo.root, {'a': 'mine', 'b': 'mine', 'c': 'mine'});
      await _discard(repo, [' M a']);
      expect(repo.files(), {'a': 'a', 'b': 'mine', 'c': 'mine'});
    });

  });

  group('not in the last commit', () {
    test('staged new files are deleted from disk and index', () async {
      final repo = await GitRepo.create(committed: {'keep': 'keep'});
      fill(repo.root, {'a': 'a', 'am': 'am', 'ad': 'ad', 'ita': 'ita', 'n/a': 'n'});
      await repo.run(['add', 'a', 'am', 'ad', 'n']);
      await repo.run(['add', '-N', 'ita']);
      repo
        ..write('am', 'edited')
        ..delete('ad');

      final outcome =
          await _discard(repo, ['A  a', 'AM am', 'AD ad', ' A ita', 'A  n/a']);

      expect(repo.files(), {'keep': 'keep'});
      expect(await repo.status(), isEmpty);
      _expectOutcome(outcome, deleted: ['a', 'am', 'ad', 'ita', 'n/a']);
    });

    test('a rename gets its old name back, whatever happened to the new one',
        () async {
      final names = ['plain', 'edited', 'gone', 'unstaged', 'moved'];
      final repo = await GitRepo.create(
          committed: {for (final n in names) 'old/$n': _text(n)});
      final committed = repo.files();
      for (final n in names) {
        if (n != 'unstaged') {
          await repo.run(['mv', 'old/$n', n == 'moved' ? 'old/moved2' : n]);
        }
      }
      File(repo.path('old/unstaged')).renameSync(repo.path('unstaged'));
      await repo.run(['add', '-N', 'unstaged']);
      repo
        ..write('edited', '${_text('edited')}mine')
        ..delete('gone');

      final outcome = await _discard(repo, [
        'R  plain', 'RM edited', 'RD gone', ' R unstaged', 'R  old/moved2', //
      ]);

      expect(repo.files(), committed);
      expect(await repo.status(), isEmpty);
      _expectOutcome(outcome,
          restored: [for (final n in names) 'old/$n'],
          deleted: ['plain', 'edited', 'gone', 'unstaged', 'old/moved2']);
    });

    test('a copy is deleted, the file it comes from is not touched', () async {
      final repo = await GitRepo.create(committed: {'a': _text('a')});
      await repo.run(['config', 'status.renames', 'copies']);
      fill(repo.root, {'a': '${_text('a')}mine', 'b': _text('a')});
      await repo.run(['add', '-A']);

      _expectOutcome(await _discard(repo, ['C  b']), deleted: ['b']);
      expect(repo.files(), {'a': '${_text('a')}mine'});
    });

    test('untracked files and links are deleted, the target of a link is not',
        () async {
      final repo = await GitRepo.create(committed: {'keep': 'keep'});
      final outside = fill('${repo.temp}/outside', {'.git/HEAD': 'x', 'f': 'f'});
      fill(repo.root, {'u': 'u', 'dir/sub/f': 'f'});
      repo
        ..link('broken', 'nowhere')
        ..link('folder', '../outside')
        ..link('dir/repo', '../../outside');

      final outcome =
          await _discard(repo, ['?? u', '?? broken', '?? folder', '?? dir/']);

      expect(repo.files(), {'keep': 'keep'});
      expect(snapshot('${repo.temp}/outside'), outside);
      _expectOutcome(outcome, deleted: ['u', 'broken', 'folder', 'dir/']);
    });

    test('ignored files in an untracked folder stay, and it is said', () async {
      final repo = await GitRepo.create(committed: {'.gitignore': '*.log\n'});
      fill(repo.root, {'dir/a': 'a', 'dir/sub/x.log': 'log'});

      _expectOutcome(await _discard(repo, ['?? dir/']), kept: ['dir/']);

      expect(repo.files(), {
        '.gitignore': '*.log\n', //
        'dir': '<folder>', 'dir/sub': '<folder>', 'dir/sub/x.log': 'log',
      });
    });
  });

  test('all seven kinds of conflict go back to the last commit', () async {
    final repo = await GitRepo.create(committed: {
      'uu': 'base', 'ud': 'base', 'du': 'base', 'dd': _text('dd'), //
    });
    await repo.run(['checkout', '-q', '-b', 'theirs']);
    await repo.run(['mv', 'dd', 'ua']);
    repo.delete('ud');
    await repo.commit({'uu': 'theirs', 'du': 'theirs', 'aa': 'theirs'});
    await repo.run(['checkout', '-q', 'main']);
    await repo.run(['mv', 'dd', 'au']);
    repo.delete('du');
    await repo.commit({'uu': 'ours', 'ud': 'ours', 'aa': 'ours'});
    final ours = repo.files();
    await repo.run(['merge', 'theirs'], fails: true);

    final outcome = await _discard(repo,
        ['UU uu', 'UD ud', 'DU du', 'DD dd', 'AU au', 'UA ua', 'AA aa']);

    expect(repo.files(), ours);
    expect(await repo.status(), isEmpty);
    _expectOutcome(outcome,
        restored: ['uu', 'ud', 'au', 'aa'], deleted: ['du', 'dd', 'ua']);
  });

  group('names that mean something to git or the shell', () {
    // Mỗi tên đi kèm các file mà nó khớp nếu git đọc nó như một mẫu hay một tùy chọn.
    const odd = [
      '[x]', '*', '-rf', '--', ':(top)x', ':x', 'my file', 'tài liệu', //
      'two\nlines', 'a -> b', ' lead', 'trail ', '"q"', "it's", r'$HOME', '`x`',
      'R&D.txt', 'a^b', '100%.txt', 'a;b',
    ];
    Map<String, String> all(String text) =>
        {for (final n in [...odd, 'x', 'y']) n: text};
    final others = {'x': 'mine', 'y': 'mine'};

    test('restores exactly the selected files', () async {
      final repo = await GitRepo.create(committed: all('committed'));
      fill(repo.root, all('mine'));
      _expectOutcome(await _discard(repo, [for (final n in odd) ' M $n']),
          restored: odd);
      expect(repo.files(), {...all('committed'), ...others});
    });

    test('deletes exactly the selected staged files', () async {
      final repo = await GitRepo.create(committed: {'keep': 'keep'});
      fill(repo.root, all('mine'));
      await repo.run(['add', '-A']);
      _expectOutcome(await _discard(repo, [for (final n in odd) 'A  $n']),
          deleted: odd);
      expect(repo.files(), {'keep': 'keep', ...others});
    });

    test('deletes exactly the selected untracked files and folders', () async {
      final repo = await GitRepo.create(committed: {'keep': 'keep'});
      fill(repo.root, {
        ...all('mine'), //
        '[d]/f': 'selected', 'd/f': 'mine', 'e/[f]': 'mine',
      });
      _expectOutcome(
          await _discard(repo, [for (final n in odd) '?? $n', '?? [d]/']),
          deleted: [...odd, '[d]/']);
      expect(repo.files(), {
        'keep': 'keep', ...others, 'd': '<folder>', 'd/f': 'mine', //
        'e': '<folder>', 'e/[f]': 'mine',
      });
    });

    test('every command that gets a name gets it literally', () async {
      final repo = await GitRepo.create(committed: {'m': 'm'});
      fill(repo.root, {'m': 'mine', 'u': 'u', 'a': 'a'});
      await repo.run(['add', 'a']);
      final status = await _pick(repo, [' M m', '?? u', 'A  a']);
      repo.takeCommands();
      await GitDiscardService.discard(
          root: status.root, items: status.changes);
      final destructive = repo.takeCommands().where(
          (c) => const {'clean', 'checkout', 'rm'}.contains(c.split(' ').first));
      expect(
          destructive,
          unorderedEquals(
              ['clean literal=1', 'checkout literal=1', 'rm literal=1']));
    });
  });

  group('an untracked folder with a git repo in it is refused, all of it stays:',
      () {
    const bare = {
      'HEAD': 'ref: refs/heads/main\n', 'config': '[core]\n\tbare = true\n', //
      'objects/ab/cd': 'blob', 'refs/heads/main': 'sha',
    };
    final kinds = <String, Map<String, String>>{
      'the folder itself': {'dir/.git/HEAD': 'x', 'dir/a': 'a'},
      'deep inside': {'dir/a': 'a', 'dir/b/c/d/.git/HEAD': 'x'},
      'a worktree or submodule (.git is a file)': {
        'dir/a': 'a',
        'dir/b/.git': 'gitdir: /somewhere\n',
      },
      'a bare repo': {for (final e in bare.entries) 'dir/${e.key}': e.value},
      'a bare repo deep inside': {
        'dir/a': 'a',
        for (final e in bare.entries) 'dir/b/c.git/${e.key}': e.value,
      },
      'in an ignored folder': {'dir/a': 'a', 'dir/build/x/.git/HEAD': 'x'},
    };
    kinds.forEach((kind, files) {
      test(kind, () async {
        final repo = await GitRepo.create(committed: {'.gitignore': 'build\n'});
        fill(repo.root, files);
        await _expectRefused(repo, ['?? dir/'], 'there is a git repository in it');
      });
    });

    test('a real clone with a commit that was never pushed', () async {
      final repo = await GitRepo.create(committed: {'a': 'a'});
      await repo.run(['clone', '-q', repo.root, 'copy']);
      await repo.commit({'work': 'unpushed'}, dir: repo.path('copy'));
      final log = await repo.run(['log', '--format=%H'], dir: repo.path('copy'));

      final before = await repo.state();
      final outcome = await _discard(repo, ['?? copy/']);
      expect(await repo.state(), before);
      expect(await repo.run(['log', '--format=%H'], dir: repo.path('copy')), log);
      _expectOutcome(outcome, errors: [endsWith(repo.path('copy'))]);
    });
  });

  test('a folder with HEAD, but no repo, is deleted', () async {
    final repo = await GitRepo.create(committed: {'a': 'a'});
    fill(repo.root, {'dir/HEAD': 'x', 'dir/objects/o': 'x'});
    _expectOutcome(await _discard(repo, ['?? dir/']), deleted: ['dir/']);
    expect(repo.files(), {'a': 'a'});
  });

  group('refused, nothing is changed:', () {
    test('a folder that cannot be searched for a repo', () async {
      final repo = await GitRepo.create(committed: {'a': 'a'});
      final files =
          fill(repo.root, {'dir/a': 'a', 'dir/locked/.git/HEAD': 'x'});
      lockFolder(repo.path('dir/locked'), mode: '000');
      final outcome = await _discard(repo, ['?? dir/']);
      unlockFolder(repo.path('dir/locked'));
      expect(snapshot(repo.root), {...files, '.git/index': isA<String>()});
      _expectOutcome(outcome, errors: [contains('locked')]);
    });

    test('a changed submodule', () async {
      final repo = await GitRepo.create(committed: {'a': 'a'});
      Directory(repo.path('sub')).createSync();
      await repo.run(['init', '-q'], dir: repo.path('sub'));
      await repo.commit({'s': 's'}, dir: repo.path('sub'));
      await repo.run(['add', 'sub']);
      await _expectRefused(repo, ['A  sub'], 'submodule');
      await repo.run(['commit', '-q', '-m', 'sub']);
      repo.write('sub/s', 'mine');
      await _expectRefused(repo, [' M sub'], 'submodule');
    });

    test('a deleted file with a new file at its place', () async {
      final repo = await GitRepo.create(committed: {'a': 'old'});
      await repo.run(['rm', '-q', 'a']);
      repo.write('a', 'new');
      await _expectRefused(repo, ['D  a'], 'there is another file at a');
    });

    test('a deleted file with a broken link at its place', () async {
      final repo = await GitRepo.create(committed: {'a': 'old'});
      await repo.run(['rm', '-q', 'a']);
      repo.link('a', 'nowhere');
      await _expectRefused(repo, ['D  a'], 'there is another file at a');
    });

    test('a deleted file with a folder at its place', () async {
      final repo = await GitRepo.create(committed: {'a': 'old'});
      repo
        ..delete('a')
        ..write('a/new', 'new');
      await _expectRefused(repo, [' D a'], 'a folder');
    });

    test('a rename whose old name is used again', () async {
      final repo = await GitRepo.create(committed: {'a': _text('a')});
      await repo.run(['mv', 'a', 'b']);
      repo.write('a', 'new');
      await _expectRefused(repo, ['R  b'], 'there is another file at a');
    });

  });

  // Hộp xác nhận nói về danh sách lúc đó. Nếu một mục không còn như vậy thì người
  // dùng chưa đồng ý với điều sẽ xảy ra.
  group('changed after the confirmation, so refused:', () {
    void row(String name, String selected, Map<String, String> files,
        Future<void> Function(GitRepo repo) change,
        {Future<void> Function(GitRepo repo)? arrange}) {
      test(name, () async {
        final repo = await GitRepo.create(committed: {'a': 'a'});
        fill(repo.root, files);
        await arrange?.call(repo);
        final status = await _pick(repo, [selected]);
        await change(repo);
        final before = await repo.state();
        final outcome = await GitDiscardService.discard(
            root: status.root, items: status.changes);
        expect(await repo.state(), before);
        _expectOutcome(outcome, errors: [
          allOf(startsWith('${selected.substring(3)}: '),
              contains('changed since the list was read')),
        ]);
      });
    }

    row('a changed file that is gone', ' M a', {'a': 'mine'},
        (repo) async => repo.delete('a'));
    row('a changed file that is a folder now', ' M a', {'a': 'mine'},
        (repo) async => repo
          ..delete('a')
          ..write('a/new', 'new'));
    row('an untracked file that is gone', '?? u', {'u': 'mine'},
        (repo) async => repo.delete('u'));
    row('an untracked file that is staged now', '?? u', {'u': 'mine'},
        (repo) => repo.run(['add', 'u']));
    row('an untracked folder that is staged now', '?? dir/', {'dir/u': 'mine'},
        (repo) => repo.run(['add', 'dir']));
    row('an untracked folder that is committed now', '?? dir/',
        {'dir/u': 'mine'}, (repo) => repo.commit({}));
    row('a staged new file that is committed now', 'A  n', {'n': 'mine'},
        (repo) => repo.run(['commit', '-q', '-m', 'n']),
        arrange: (repo) => repo.run(['add', 'n']));
    row('a rename that comes from another file now', 'R  n', {},
        (repo) async {
      await repo.run(['mv', 'n', 'x']);
      await repo.run(['mv', 'y', 'n']);
    }, arrange: (repo) async {
      await repo.commit({'x': _text('same'), 'y': _text('same')});
      await repo.run(['mv', 'x', 'n']);
    });
  });

  group('between the check and the command:', () {
    // [script] đứng thay git; `real` trong đó là git thật.
    Future<DiscardOutcome> discard(
        GitRepo repo, String selected, String script) async {
      final status = await _pick(repo, [selected]);
      GitService.debugOverrideCachedGitPath(writeScript(
          '${repo.temp}/late/git', 'real() { \'${repo.git}\' "\$@"; }\n$script'));
      return GitDiscardService.discard(
          root: status.root, items: status.changes);
    }

    test('a deleted file that comes back is kept', () async {
      final repo = await GitRepo.create(committed: {'a': 'old'});
      repo.delete('a');
      final outcome = await discard(repo, ' D a',
          'real "\$@" || exit\n[ "\$1" != status ] || printf new > a');
      expect(repo.files(), {'a': 'new'});
      _expectOutcome(outcome, errors: [contains('there is another file at a')]);
    });

    test('an untracked file that vanishes was not deleted by us', () async {
      final repo = await GitRepo.create(committed: {'a': 'a'});
      repo.write('u', 'u');
      final outcome = await discard(repo, '?? u',
          'real "\$@" || exit\n[ "\$1" != status ] || rm u');
      _expectOutcome(outcome, errors: ['u: not found']);
    });

    test('a file that git leaves without a word is not called deleted',
        () async {
      final repo = await GitRepo.create(committed: {'a': 'a'});
      repo.write('u', 'u');
      final outcome =
          await discard(repo, '?? u', '[ "\$1" = clean ] || real "\$@"');
      expect(repo.files(), {'a': 'a', 'u': 'u'});
      _expectOutcome(outcome, errors: ['u: git did not delete it']);
    });
  });

  test('when git cannot read the status any more, it says why', () async {
    final repo = await GitRepo.create(committed: {'a': 'a'});
    fill(repo.root, {'a': 'mine', 'u': 'mine'});
    final status = await _pick(repo, [' M a', '?? u']);
    repo.write('.git/index', 'this is not an index, just some text');
    final outcome = await GitDiscardService.discard(
        root: status.root, items: status.changes);
    expect(repo.files(), {'a': 'mine', 'u': 'mine'});
    _expectOutcome(outcome, errors: [contains('index file')]);
  });

  // `git checkout` xóa bất cứ thứ gì đứng ở chỗ một thư mục cha của file cần khôi
  // phục, kể cả file mới mà người dùng không chọn.
  group('never replaces something new where a parent folder was:', () {
    Future<GitRepo> withoutFolder() async {
      final repo = await GitRepo.create(committed: {'dir/sub/f': _text('f')});
      Directory(repo.path('dir')).deleteSync(recursive: true);
      return repo;
    }

    test('a file', () async {
      final repo = await withoutFolder();
      repo.write('dir', 'NEW');
      await _expectRefused(repo, [' D dir/sub/f'], 'dir');
    });

    test('a file, for a staged deletion', () async {
      final repo = await withoutFolder();
      await repo.run(['add', '-A']);
      repo.write('dir', 'NEW');
      await _expectRefused(repo, ['D  dir/sub/f'], 'dir');
    });

    test('an ignored file, which the dialog cannot show', () async {
      final repo = await withoutFolder();
      fill(repo.root, {'dir': 'NEW', '.git/info/exclude': 'dir\n'});
      await _expectRefused(repo, [' D dir/sub/f'], 'dir');
    });

    test('a link', () async {
      final repo = await withoutFolder();
      fill('${repo.temp}/outside', {'other': 'x'});
      repo.link('dir', '../outside');
      await _expectRefused(repo, [' D dir/sub/f'], 'dir');
      expect(snapshot('${repo.temp}/outside'), {'other': 'x'});
    });

    test('a file, for the old name of a rename', () async {
      final repo = await GitRepo.create(committed: {'dir/f': _text('f')});
      await repo.run(['mv', 'dir/f', 'g']);
      final dir = Directory(repo.path('dir'));
      if (dir.existsSync()) dir.deleteSync();
      repo.write('dir', 'NEW');
      await _expectRefused(repo, ['R  g'], 'dir');
    });

    test('a file further down', () async {
      final repo = await GitRepo.create(
          committed: {'dir/sub/f': _text('f'), 'dir/keep': 'keep'});
      Directory(repo.path('dir/sub')).deleteSync(recursive: true);
      repo.write('dir/sub', 'NEW');
      await _expectRefused(repo, [' D dir/sub/f'], 'another file at dir/sub');
    });

    test('a file further down, for the old name of a rename', () async {
      final repo = await GitRepo.create(
          committed: {'dir/sub/f': _text('f'), 'dir/keep': 'keep'});
      await repo.run(['mv', 'dir/sub/f', 'g']);
      _removeEmpty(repo, 'dir/sub');
      repo.write('dir/sub', 'NEW');
      await _expectRefused(repo, ['R  g'], 'another file at dir/sub');
    });

    test('a link, for the old name of a rename', () async {
      final repo = await GitRepo.create(committed: {'dir/f': _text('f')});
      await repo.run(['mv', 'dir/f', 'g']);
      _removeEmpty(repo, 'dir');
      fill('${repo.temp}/outside', {'other': 'x'});
      repo.link('dir', '../outside');
      await _expectRefused(repo, ['R  g'], 'another file at dir');
      expect(snapshot('${repo.temp}/outside'), {'other': 'x'});
    });

    test('a staged new file', () async {
      final repo = await withoutFolder();
      repo.write('dir', 'NEW');
      await repo.run(['add', '-A']);
      await _expectRefused(repo, ['D  dir/sub/f'], 'dir');
    });

    test('selected too: the new file is deleted first, then it is restored',
        () async {
      final repo = await withoutFolder();
      repo.write('dir', 'NEW');
      _expectOutcome(await _discard(repo, [' D dir/sub/f', '?? dir']),
          restored: ['dir/sub/f'], deleted: ['dir']);
      expect(await repo.status(), isEmpty);
    });
  });

  // Thư mục chứa file mới đã được chuyển ra ngoài repo và thay bằng một link:
  // `git rm -f` đi qua link và xóa file thật ở bên ngoài.
  group('never deletes through a link to a folder:', () {
    Future<void> check(GitRepo repo, String selected) async {
      Directory(repo.path('dir')).renameSync('${repo.temp}/outside');
      repo.link('dir', '../outside');
      final outside = snapshot('${repo.temp}/outside');
      expect(outside, contains('new'));
      final before = await repo.state();
      final outcome = await _discard(repo, [selected]);
      expect(snapshot('${repo.temp}/outside'), outside);
      expect(await repo.state(), before);
      _expectOutcome(outcome, errors: [startsWith('dir/new: ')]);
    }

    test('a staged new file', () async {
      final repo = await GitRepo.create(committed: {'a': 'a'});
      repo.write('dir/new', 'mine');
      await repo.run(['add', 'dir/new']);
      await check(repo, 'AD dir/new');
    });

    test('the new name of a rename', () async {
      final repo = await GitRepo.create(committed: {'a': _text('a')});
      Directory(repo.path('dir')).createSync();
      await repo.run(['mv', 'a', 'dir/new']);
      await check(repo, 'RD dir/new');
    });
  });

  group('a new file at the place of a file to restore', () {
    test('both selected: the new one is deleted, the old one restored',
        () async {
      final repo =
          await GitRepo.create(committed: {'a': 'old', 'r': _text('r')});
      await repo.run(['rm', '-q', 'a']);
      await repo.run(['mv', 'r', 's']);
      fill(repo.root, {'a': 'new', 'r': 'new'});
      final outcome =
          await _discard(repo, ['D  a', 'R  s', '?? a', '?? r']);
      expect(repo.files(), {'a': 'old', 'r': _text('r')});
      expect(await repo.status(), isEmpty);
      _expectOutcome(outcome,
          restored: ['a', 'r'], deleted: ['a', 'r', 's']);
    });

    test('only the new one selected: the deletion stays', () async {
      final repo = await GitRepo.create(committed: {'a': 'old', 'b': 'b'});
      await repo.run(['rm', '-q', 'a']);
      repo.write('a', 'new');
      _expectOutcome(await _discard(repo, ['?? a']), deleted: ['a']);
      expect(repo.files(), {'b': 'b'});
      expect(await repo.status(), ['D  a']);
    });
  });

  test('a folder git cannot delete is an error, not a success', () async {
    final repo = await GitRepo.create(committed: {'a': 'a'});
    repo.write('dir/locked/f', 'mine');
    lockFolder(repo.path('dir/locked'));
    final outcome = await _discard(repo, ['?? dir/']);
    expect(repo.files(), containsPair('dir/locked/f', 'mine'));
    _expectOutcome(outcome, errors: [contains('dir/locked')]);
  });

  test('a file replaced by a folder of staged files goes back in one go',
      () async {
    final repo = await GitRepo.create(committed: {'top': 'old'});
    await repo.run(['rm', '-q', 'top']);
    repo.write('top/n', 'new');
    await repo.run(['add', 'top/n']);
    _expectOutcome(await _discard(repo, ['D  top', 'A  top/n']),
        restored: ['top'], deleted: ['top/n']);
    expect(repo.files(), {'top': 'old'});
    expect(await repo.status(), isEmpty);
  });

  test('a rename that only changes upper and lower case', () async {
    final repo = await GitRepo.create(committed: {'top': _text('top')});
    if (!File(repo.path('TOP')).existsSync()) {
      return markTestSkipped('ổ đĩa này phân biệt chữ hoa');
    }
    await repo.run(['mv', 'top', 'Top']);
    final outcome = await _discard(repo, ['R  Top']);
    expect(outcome.errors, isEmpty);
    expect(repo.files(), {'top': _text('top')});
    expect(await repo.status(), isEmpty);
  });

  for (final names in [
    ['f'],
    ['f', 'sub/g'],
  ]) {
    test(
        'a renamed folder that only changes upper and lower case, '
        '${names.length} files', () async {
      final repo = await GitRepo.create(
          committed: {for (final n in names) 'top/$n': _text(n)});
      if (!Directory(repo.path('TOP')).existsSync()) {
        return markTestSkipped('ổ đĩa này phân biệt chữ hoa');
      }
      final committed = repo.files();
      await repo.run(['mv', 'top', 'tmp']);
      await repo.run(['mv', 'tmp', 'Top']);
      _expectOutcome(
          await _discardAll(
              repo, [for (final n in names) 'R  top/$n → Top/$n']),
          restored: [for (final n in names) 'top/$n'],
          deleted: [for (final n in names) 'Top/$n']);
      // Từng file một: khi còn file khác bên trong thì thư mục vẫn tên `Top` trên
      // đĩa, như với `git restore`. Nội dung và index thì đúng.
      final onDisk = repo.files();
      expect(
          names.length == 1
              ? onDisk
              : {for (final e in onDisk.entries) e.key.toLowerCase(): e.value},
          committed);
      expect(await repo.status(), isEmpty);
    });
  }

  group('a rename where one name is a parent of the other:', () {
    for (final (old, now) in [('a/b', 'a'), ('a/b/c', 'a'), ('a/b/c', 'a/b')]) {
      test('$old → $now goes back', () async {
        final repo = await GitRepo.create(committed: {old: _text('x')});
        final committed = repo.files();
        await repo.run(['mv', old, 'tmp']);
        Directory(repo.path(now)).deleteSync(recursive: true);
        await repo.run(['mv', 'tmp', now]);
        _expectOutcome(await _discardAll(repo, ['R  $old → $now']),
            restored: [old], deleted: [now]);
        expect(repo.files(), committed);
        expect(await repo.status(), isEmpty);
      });
    }

    test('a → a/b is refused', () async {
      final repo = await GitRepo.create(committed: {'a': _text('x')});
      await repo.run(['mv', 'a', 'tmp']);
      Directory(repo.path('a')).createSync();
      await repo.run(['mv', 'tmp', 'a/b']);
      await _expectRefused(repo, ['R  a/b'], 'there is another file at a');
    });
  });

  // Sau `git add -N` tên cũ của một rename có thể chỉ có trong index: xóa tên mới
  // rồi thì không còn gì để khôi phục.
  group('a rename whose old name was never committed:', () {
    Future<void> renameUnstaged(GitRepo repo) async {
      File(repo.path('a')).renameSync(repo.path('b'));
      await repo.run(['add', '-N', 'b']);
    }

    Future<GitRepo> stagedNew() async {
      final repo = await GitRepo.create(committed: {'keep': 'keep'});
      repo.write('a', _text('mine'));
      await repo.run(['add', 'a']);
      await renameUnstaged(repo);
      return repo;
    }

    test('a staged new file, only the rename selected: refused', () async {
      final repo = await stagedNew();
      expect(await repo.status(), ['A  a', ' R b', 'a']);
      await _expectRefused(repo, [' R b'], 'a is not in the last commit');
      expect(repo.files(), {'keep': 'keep', 'b': _text('mine')});
    });

    test('a staged new file, both selected: takes two rounds', () async {
      final repo = await stagedNew();
      _expectOutcome(await _discardAll(repo, ['A  a', ' R a → b']),
          deleted: ['a'], errors: [contains('a is not in the last commit')]);
      expect(repo.files(), {'keep': 'keep', 'b': _text('mine')});
      _expectOutcome(await _discardAll(repo, [' A b']), deleted: ['b']);
      expect(repo.files(), {'keep': 'keep'});
      expect(await repo.status(), isEmpty);
    });

    test('the new name of another rename: the edits stay', () async {
      final repo = await GitRepo.create(committed: {'o': _text('o')});
      await repo.run(['mv', 'o', 'a']);
      await renameUnstaged(repo);
      repo.write('b', '${_text('o')}mine');
      await _expectRefused(repo, [' R b'], 'a is not in the last commit');
      expect(repo.files(), {'b': '${_text('o')}mine'});
    });

    test('a folder in the last commit had that name: refused', () async {
      final repo = await GitRepo.create(committed: {'a/x': 'x'});
      await repo.run(['rm', '-q', 'a/x']);
      repo.write('a', _text('mine'));
      await repo.run(['add', 'a']);
      await renameUnstaged(repo);
      await _expectRefused(repo, [' R b'], 'a is not in the last commit');
      expect(repo.files(), {'b': _text('mine')});
    });
  });

  group('all selected, and they touch each other:', () {
    Future<void> expectBack(GitRepo repo, Map<String, String> committed) async {
      expect(repo.files(), committed);
      expect(await repo.status(), isEmpty);
    }

    // `git add -N` sau khi xóa khỏi index: chữ thứ nhất là D, nhưng file có trên đĩa.
    test('a file renamed onto a deleted one (DR)', () async {
      final committed = {'a': _text('a'), 'b': _text('b')};
      final repo = await GitRepo.create(committed: committed);
      await repo.run(['rm', '-q', 'b']);
      File(repo.path('a')).renameSync(repo.path('b'));
      await repo.run(['add', '-N', 'b']);
      _expectOutcome(await _discardAll(repo, ['DR a → b']),
          restored: ['a', 'b']);
      await expectBack(repo, committed);
    });

    test('a file written again after its deletion (DA) is the committed one',
        () async {
      final repo = await GitRepo.create(committed: {'a': 'old'});
      await repo.run(['rm', '-q', 'a']);
      repo.write('a', 'new');
      await repo.run(['add', '-N', 'a']);
      _expectOutcome(await _discardAll(repo, ['DA a']), restored: ['a']);
      await expectBack(repo, {'a': 'old'});
    });

    for (final (how, code) in [
      ('unstaged', ' M'), ('staged', 'M '), ('with git add -N', 'DA'), //
    ]) {
      test('two files with swapped names, $how', () async {
        final committed = {'a': _text('a'), 'b': _text('b')};
        final repo = await GitRepo.create(committed: committed);
        if (code == 'DA') await repo.run(['rm', '-q', '--cached', 'a', 'b']);
        fill(repo.root, {'a': _text('b'), 'b': _text('a')});
        if (code == 'M ') await repo.run(['add', '-A']);
        if (code == 'DA') await repo.run(['add', '-N', 'a', 'b']);
        _expectOutcome(await _discardAll(repo, ['$code a', '$code b']),
            restored: ['a', 'b']);
        await expectBack(repo, committed);
      });
    }

    test('a staged chain a → b, b → c', () async {
      final committed = {'a': _text('a'), 'b': _text('b')};
      final repo = await GitRepo.create(committed: committed);
      await repo.run(['mv', 'b', 'c']);
      await repo.run(['mv', 'a', 'b']);
      _expectOutcome(await _discardAll(repo, ['D  a', 'M  b', 'A  c']),
          restored: ['a', 'b'], deleted: ['c']);
      await expectBack(repo, committed);
    });

    // Git báo hai rename, và `middle` là tên mới của cái này, tên cũ của cái kia.
    Future<GitRepo> chain(String middle, String last) async {
      final repo = await GitRepo.create(
          committed: {'first': _text('first'), middle: _text('middle')});
      await repo.run(['mv', middle, last]);
      File(repo.path('first')).renameSync(repo.path(middle));
      await repo.run(['add', '-N', middle]);
      return repo;
    }

    test('a chain of two renames', () async {
      final repo = await chain('m', 'n');
      _expectOutcome(
          await _discardAll(repo, [' R first → m', 'R  m → n']),
          restored: ['first', 'm'], deleted: ['m', 'n']);
      await expectBack(repo, {'first': _text('first'), 'm': _text('middle')});
    });

    test('a chain of two renames, listed the other way round, takes two rounds',
        () async {
      final repo = await chain('n', 'm');
      _expectOutcome(
          await _discardAll(repo, ['R  n → m', ' R first → n']),
          restored: ['first'],
          deleted: ['n'],
          errors: [contains('there is another file at n')]);
      expect(repo.files(), {'first': _text('first'), 'm': _text('middle')});
      _expectOutcome(await _discardAll(repo, ['R  n → m']),
          restored: ['n'], deleted: ['m']);
      await expectBack(repo, {'first': _text('first'), 'n': _text('middle')});
    });

    Future<GitRepo> folderAtTop() async {
      final repo = await GitRepo.create(
          committed: {'top': 'old', '.gitignore': '*.log\n'});
      await repo.run(['rm', '-q', 'top']);
      fill(repo.root, {'top/n': 'n', 'top/x/y/z': 'z'});
      await repo.run(['add', 'top']);
      fill(repo.root, {'top/u': 'u', 'top/x/y/v': 'v', 'top/x/w/deep/f': 'f'});
      return repo;
    }

    const entries = [
      'D  top', 'A  top/n', 'A  top/x/y/z', //
      '?? top/u', '?? top/x/y/v', '?? top/x/w/',
    ];
    const deleted = ['top/n', 'top/x/y/z', 'top/u', 'top/x/y/v', 'top/x/w/'];

    test('a file replaced by a folder with new files in several levels',
        () async {
      final repo = await folderAtTop();
      _expectOutcome(await _discardAll(repo, entries),
          restored: ['top'], deleted: deleted);
      await expectBack(repo, {'top': 'old', '.gitignore': '*.log\n'});
    });

    test('an ignored file in that folder keeps it, and the old file is an error',
        () async {
      final repo = await folderAtTop();
      repo.write('top/x/a.log', 'mine');
      _expectOutcome(await _discardAll(repo, entries),
          deleted: deleted, errors: [startsWith('top: not discarded')]);
      expect(repo.files(), {
        '.gitignore': '*.log\n', 'top': '<folder>', 'top/x': '<folder>', //
        'top/x/a.log': 'mine',
      });
      expect(await repo.status(), ['D  top']);
    });
  });

  test('while another git holds the index, nothing is claimed', () async {
    final repo = await GitRepo.create(committed: {'a': 'a'});
    fill(repo.root, {'a': 'mine', 'b': 'mine'});
    await repo.run(['add', 'b']);
    final status = await _pick(repo, [' M a', 'A  b']);
    repo.write('.git/index.lock', '');
    final before = await repo.state();
    final outcome = await GitDiscardService.discard(
        root: status.root, items: status.changes);
    expect(await repo.state(), before);
    _expectOutcome(outcome, errors: [
      allOf(startsWith('a: '), contains('index.lock')),
      allOf(startsWith('b: '), contains('index.lock')),
    ]);
  });

  test('a project folder inside a repo', () async {
    final repo =
        await GitRepo.create(committed: {'app/a': 'a', 'a': 'top', 'b': 'b'});
    fill(repo.root, {'app/a': 'x', 'a': 'mine', 'app/new/f': 'f', 'new/f': 'mine'});
    final status = await GitStatusParser.load(repo.path('app'));
    final outcome = await GitDiscardService.discard(root: status.root, items: [
      for (final c in status.changes)
        if (c.path.startsWith('app/')) c,
    ]);
    expect(repo.files(), {
      'app': '<folder>', 'app/a': 'a', 'a': 'mine', 'b': 'b', //
      'new': '<folder>', 'new/f': 'mine',
    });
    _expectOutcome(outcome, restored: ['app/a'], deleted: ['app/new/']);
  });

  test('a repo without a commit', () async {
    final repo = await GitRepo.create();
    fill(repo.root, {'a': 'a', 'am': 'am', 'ita': 'i', 'u': 'u', 'keep': 'k'});
    await repo.run(['add', 'a', 'am', 'keep']);
    await repo.run(['add', '-N', 'ita']);
    repo.write('am', 'edited');
    _expectOutcome(
        await _discard(repo, ['A  a', 'AM am', ' A ita', '?? u']),
        deleted: ['a', 'am', 'ita', 'u']);
    expect(repo.files(), {'keep': 'k'});
    expect(await repo.status(), ['A  keep']);
  });

  test('one that fails does not stop the others', () async {
    final repo =
        await GitRepo.create(committed: {'a': 'old', 'b': 'b', 'c': 'c'});
    await repo.run(['rm', '-q', 'a']);
    fill(repo.root,
        {'a': 'new', 'b': 'x', 'n/.git/HEAD': 'x', 'n/f': 'f', 'u': 'u', 'staged': 's'});
    await repo.run(['add', 'staged']);
    repo.delete('c');

    final outcome = await _discard(repo,
        ['D  a', ' M b', ' D c', 'A  staged', '?? n/', '?? u']);

    _expectOutcome(outcome,
        restored: ['b', 'c'],
        deleted: ['staged', 'u'],
        errors: [startsWith('n/: '), startsWith('a: ')]);
    expect(outcome.hasError, isTrue);
    expect(repo.files(), {
      'a': 'new', 'b': 'b', 'c': 'c', //
      'n': '<folder>', 'n/.git': '<folder>', 'n/.git/HEAD': 'x', 'n/f': 'f',
    });
  });
}
