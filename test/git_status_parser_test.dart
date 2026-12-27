// GitStatusParser: danh sách thay đổi mà hai dialog commit hiện, và mỗi dòng nghĩa là
// gì với Discard. Sai ở đây thì commit hoặc xóa nhầm file.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/services/git_service.dart';
import 'package:odoo_auto_config/services/git_status_parser.dart';
import 'package:path/path.dart' as p;

import 'support/folders.dart';
import 'support/git_repo.dart';

const _unmerged = {'DD', 'AU', 'UD', 'UA', 'DU', 'AA', 'UU'};

/// `XY old → new`, đủ để so cả danh sách.
List<String> _lines(List<GitFileChange> changes) =>
    [for (final c in changes) '${c.code} ${c.label}'];

void main() {
  group('GitFileChange', () {
    // Mọi cặp chữ `git status` có thể in, gồm cả cặp hiếm gặp.
    final codes = {
      for (final x in ' MTADRC'.split(''))
        for (final y in ' MTADRC'.split('')) '$x$y',
      ..._unmerged,
      '??',
    }..remove('  ');
    Set<String> where(bool Function(GitFileChange) test) =>
        {for (final code in codes) if (test(GitFileChange(code, 'a'))) code};

    test('is new when the file is not in the last commit', () {
      expect(where((c) => c.isNew), {
        '??', //
        'A ', 'AM', 'AT', 'AD', 'AR', 'AC', // AA là xung đột: có trong HEAD
        'R ', 'RM', 'RT', 'RD', 'RA', 'RR', 'RC',
        'C ', 'CM', 'CT', 'CD', 'CA', 'CR', 'CC',
        ' A', 'MA', 'TA', ' R', 'MR', 'TR', ' C', 'MC', 'TC',
        'DD', 'UA', 'DU',
      });
    });

    test('knows conflicts, renames, untracked files and staged deletions', () {
      expect(where((c) => c.isUnmerged), _unmerged);
      expect(where((c) => c.isRename), {
        'R ', 'RM', 'RT', 'RA', 'RD', 'RR', 'RC', //
        ' R', 'MR', 'TR', 'AR', 'DR', 'CR',
      });
      expect(where((c) => c.isUntracked), {'??'});
      expect(where((c) => c.isStagedDeletion), {'D '});
      expect(where((c) => c.isMissing),
          {'D ', ' D', 'MD', 'TD', 'AD', 'RD', 'CD'}); // DD, UD là xung đột
    });

    test('is the same only with the same letters, path and old path', () {
      const change = GitFileChange('R ', 'b', oldPath: 'a');
      expect(change.isSameAs(GitStatusParser.parse('R  b\x00a\x00').single),
          isTrue);
      for (final other in const [
        GitFileChange('RM', 'b', oldPath: 'a'),
        GitFileChange('R ', 'B', oldPath: 'a'),
        GitFileChange('R ', 'b', oldPath: 'c'),
        GitFileChange('R ', 'b'),
      ]) {
        expect(change.isSameAs(other), isFalse, reason: '${other.code} ${other.label}');
      }
    });

    test('shows the letters without padding, a folder by its slash', () {
      expect(const GitFileChange(' M', 'a').status, 'M');
      expect(const GitFileChange('??', 'a/').isFolder, isTrue);
      expect(const GitFileChange('??', 'a/b').isFolder, isFalse);
      expect(const GitFileChange('R ', 'b', oldPath: 'a').label, 'a → b');
    });
  });

  group('parse', () {
    test('no output, no changes', () {
      expect(GitStatusParser.parse(''), isEmpty);
    });

    test('only a rename or copy is followed by its old path', () {
      final changes = GitStatusParser.parse('R  new\x00old\x00 M m\x00'
          'RM n2\x00o2\x00 R n3\x00o3\x00C  c\x00src\x00 C c2\x00s2\x00'
          'UU u\x00D  d\x00?? x/\x00');
      expect(_lines(changes), [
        'R  old → new', ' M m', 'RM o2 → n2', ' R o3 → n3', //
        'C  src → c', ' C s2 → c2', 'UU u', 'D  d', '?? x/',
      ]);
    });

    test('an old path that looks like an entry is not one', () {
      expect(_lines(GitStatusParser.parse('R  b\x00?? a\x00?? c\x00')),
          ['R  ?? a → b', '?? c']);
    });
  });

  group('load', () {
    const names = [
      'my file.txt', 'tài liệu.txt', '한글.txt', '"quoted".txt', "it's.txt", //
      'two\nlines.txt', 'a -> b.txt', ' lead', 'trail ', '[x]', '*',
      'back\\slash', '-rf', ':(top)x', r'$HOME', 'tab\there',
      'R&D.txt', 'a^b', '100%.txt', 'a;b', '`x`',
    ];

    test('returns every name as it is on disk', () async {
      final repo = await GitRepo.create();
      fill(repo.root, {for (final name in names) name: 'x'});

      final untracked = await GitStatusParser.load(repo.root);
      await repo.run(['add', '-A']);
      final staged = await GitStatusParser.load(repo.root);

      expect(untracked.error, isNull);
      expect(untracked.root, repo.root);
      expect(untracked.changes.map((c) => c.path), unorderedEquals(names));
      expect(_lines(staged.changes),
          unorderedEquals([for (final name in names) 'A  $name']));
    });

    test('returns both names of a rename', () async {
      final repo = await GitRepo.create(
          committed: {'cũ -> một.txt': 'some text\n' * 5, 'z': 'z'});
      await repo.run(['mv', 'cũ -> một.txt', 'mới "2".txt']);
      repo.write('z', 'changed');

      final status = await GitStatusParser.load(repo.root);

      expect(_lines(status.changes),
          ['R  cũ -> một.txt → mới "2".txt', ' M z']);
    });

    test('a project folder inside a repo: paths are relative to the repo',
        () async {
      final repo = await GitRepo.create(committed: {'app/a': 'a', 'b': 'b'});
      fill(repo.root, {'app/a': 'x', 'b': 'x'});

      final status = await GitStatusParser.load(repo.path('app'));

      expect(status.root, repo.root);
      expect(_lines(status.changes), [' M app/a', ' M b']);
    });

    // Git bỏ qua một `.git` hỏng và đi lên: thay đổi của repo cha không phải của
    // project này.
    const broken = <String, Map<String, String>>{
      'empty': {},
      'without HEAD': {'app/.git/config': '[core]\n'},
      'a file that points nowhere': {'app/.git': 'gitdir: nowhere\n'},
    };
    broken.forEach((kind, files) {
      test('a project whose own .git is $kind is an error, not the parent repo',
          () async {
        final repo = await GitRepo.create(committed: {'app/a': 'a', 'b': 'b'});
        fill(repo.root, {'app/a': 'x', 'b': 'x', ...files});
        if (files.isEmpty) Directory(repo.path('app/.git')).createSync();
        final status = await GitStatusParser.load(repo.path('app'));
        expect(status.error, isNotNull);
        expect(status.changes, isEmpty);
      });
    });

    test('a project opened through a link', () async {
      final repo = await GitRepo.create(committed: {'a': 'a'});
      repo.write('a', 'x');
      final link = p.join(repo.temp, 'link');
      Link(link).createSync(repo.root);
      final status = await GitStatusParser.load(link);
      expect(status.error, isNull);
      expect(File(p.join(status.root, 'a')).readAsStringSync(), 'x');
      expect(_lines(status.changes), [' M a']);
    });

    test('a worktree and a submodule are repos of their own', () async {
      final repo = await GitRepo.create(committed: {'a': 'a'});
      await repo.run(['worktree', 'add', '-q', '../tree']);
      await repo.run(['submodule', '--quiet', 'add', '../repo/.git', 'sub']);
      for (final root in [p.join(repo.temp, 'tree'), repo.path('sub')]) {
        fill(root, {'a': 'x'});
        final status = await GitStatusParser.load(root);
        expect(status.error, isNull);
        expect(status.root, root);
        expect(_lines(status.changes), [' M a']);
      }
    });

    test('a repo without changes', () async {
      final repo = await GitRepo.create(committed: {'a': 'a'});
      final status = await GitStatusParser.load(repo.root);
      expect(status.changes, isEmpty);
      expect(status.error, isNull);
    });

    test('a folder outside any repo is an error', () async {
      final repo = await GitRepo.create();
      final status = await GitStatusParser.load(repo.temp);
      expect(status.error, contains('not a git repository'));
      expect(status.changes, isEmpty);
    });

    test('a status that fails is an error, not "no changes"', () async {
      final repo = await GitRepo.create(committed: {'a': 'a'});
      repo.write('.git/index', 'this is not an index, just some text');
      final status = await GitStatusParser.load(repo.root);
      expect(status.error, contains('index'));
      expect(status.changes, isEmpty);
    });

    group('with a stand-in for git', () {
      late String temp;
      setUp(() {
        final dir = Directory.systemTemp.createTempSync('git_status_parser_');
        temp = dir.path;
        addTearDown(() => dir.deleteSync(recursive: true));
        addTearDown(() => GitService.debugOverrideCachedGitPath(null));
      });
      void git(String body) => GitService.debugOverrideCachedGitPath(
          writeScript(p.join(temp, 'git'), body));

      test('a failure without a message names the command and the code',
          () async {
        git('[ "\$1" = status ] && exit 7\necho /top');
        expect((await GitStatusParser.load(temp)).error,
            'git status failed (exit 7)');
      });

      test('a name that is not UTF-8 does not hide the others', () async {
        git('if [ "\$1" = status ]; then printf \'?? \\377a\\0?? b\\0\'\n'
            'else echo /top; fi');
        final status = await GitStatusParser.load(temp);
        expect(_lines(status.changes), ['?? \uFFFDa', '?? b']);
      });

      test('the root of Git for Windows loses its line end only', () async {
        git('[ "\$1" = status ] || printf \'C:/my repo \\r\\n\'');
        expect((await GitStatusParser.load(temp)).root, 'C:/my repo ');
      });
    });
  });
}
