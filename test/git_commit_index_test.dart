// Khi có file staged mà không được tick, commit được tạo từ một index riêng trong thư mục
// git. Index đó không được sót lại, và index thật chỉ đổi ở những file đã tick. Repo git thật.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/services/git_commit_service.dart';
import 'package:odoo_auto_config/services/git_service.dart';
import 'package:odoo_auto_config/services/git_status_parser.dart';

import 'support/commit_checks.dart';
import 'support/folders.dart';
import 'support/git_repo.dart';

const _others = ['M  staged', ' M unstaged', '?? untracked'];

Future<GitRepo> _repo({required bool others}) async {
  final repo = await GitRepo.create(
      committed: {'k': 'v1', 'gone': 'v1', 'staged': 'v1', 'unstaged': 'v1'});
  if (others) {
    fill(repo.root, {'staged': 'v2', 'unstaged': 'v2', 'untracked': 'new'});
    await repo.run(['add', 'staged']);
  }
  return repo;
}

void _hook(GitRepo repo, String name, String body) =>
    writeScript(repo.path('.git/hooks/$name'), body);

String _indexName() => 'odoo-auto-config-index-$pid';

/// Cho app chạy git qua một script làm [body] trước mỗi lệnh.
void _beforeGit(GitRepo repo, String body) => GitService.debugOverrideCachedGitPath(
    writeScript('${repo.temp}/bin/wrapped-git', '$body\nexec "${repo.git}" "\$@"'));

const _loose = ['loose 134', 'loose 331', 'loose 1030', 'loose 1099'];

void main() {
  test('a hook sees only what is ticked', () async {
    final repo = await _repo(others: true);
    repo.write('k', 'v2');
    _hook(repo, 'pre-commit',
        'git diff --cached --name-only | sed "s/^/checked: /"');
    final commit =
        await repo.expectCommit([' M k'], {'k': 'v2'}, left: _others);
    expect(commit.log.where((l) => l.startsWith('checked: ')), ['checked: k']);
  });

  test('every git command, and the hook, gets the common environment without '
      'literal pathspecs', () async {
    for (final others in [true, false]) {
      final repo = await _repo(others: others);
      repo.write('k', 'v2');
      repo.write('n', 'n');
      repo.delete('gone');
      const environment = 'prompt=\$GIT_TERMINAL_PROMPT '
          'speed=\$GIT_HTTP_LOW_SPEED_LIMIT/\$GIT_HTTP_LOW_SPEED_TIME '
          'lang=\$LANGUAGE literal=\$GIT_LITERAL_PATHSPECS.';
      _hook(repo, 'pre-commit',
          'echo "$environment"; echo "index=\$GIT_INDEX_FILE"');
      final log = File('${repo.temp}/calls.log');
      _beforeGit(repo, 'echo "$environment \$*" >> "${log.path}"');

      final commit =
          await repo.commitTicked([' M k', ' D gone', '?? n'], message: 'msg');
      expect(commit.outcome.committed, isTrue, reason: commit.log.join('\n'));
      const common = 'prompt=0 speed=1/300 lang=en literal=.';
      expect(commit.log, contains(common));
      final calls = log.readAsLinesSync();
      for (final command in ['update-index', 'add', 'commit']) {
        expect(calls.where((l) => l.contains(' $command ')), isNotEmpty);
      }
      expect(calls, everyElement(startsWith('$common ')));
      expect(
          commit.log.singleWhere((l) => l.startsWith('index=')),
          others
              ? 'index=${repo.path('.git/${_indexName()}')}'
              : isNot(contains(_indexName())));
    }
  });

  test('the index of its own is gone when git cannot be started any more',
      () async {
    final repo = await _repo(others: true);
    repo.write('k', 'v2');
    final gitFiles = repo.gitFolder();
    // Git biến mất sau khi index riêng đã được tạo.
    _beforeGit(repo,
        '[ "\$1" = update-index ] && [ -n "\$GIT_INDEX_FILE" ] && rm "\$0"');
    await expectLater(
        repo.commitTicked([' M k']), throwsA(isA<ProcessException>()));
    expect(File('${repo.temp}/bin/wrapped-git').existsSync(), isFalse);
    expect(await repo.commitCount(), 1);
    expect(await repo.status(), unorderedEquals(['M  k', ..._others]));
    expect(repo.gitFolder().difference(gitFiles), isEmpty);
  });

  test('nothing is committed when a deletion cannot be staged', () async {
    for (final others in [true, false]) {
      final repo = await _repo(others: others);
      repo.delete('gone');
      _beforeGit(
          repo,
          '[ "\$1 \$2" = "update-index --force-remove" ] && '
          '{ echo broken >&2; exit 9; }');
      final before = await repo.state();
      final commit = await repo.commitTicked([' D gone']);
      expect(commit.outcome.exitCode, 9);
      expect(commit.log, ['broken']);
      expect(await repo.state(), before);
    }
  });

  test('nothing is committed when the index cannot be listed', () async {
    final repo = await _repo(others: true);
    repo.write('k', 'v2');
    _beforeGit(repo,
        '[ "\$1 \$2" = "ls-files --stage" ] && { echo broken >&2; exit 9; }');
    final commit = await repo.commitTicked([' M k']);
    expect(commit.outcome.exitCode, 9);
    expect(commit.log, ['broken']);
    expect(await repo.commitCount(), 1);
  });

  // `git gc` chạy với index riêng không thấy nội dung chỉ có trong index thật, và xóa nó.
  test('the clean-up after a commit keeps the text of the other staged files',
      () async {
    final repo = await GitRepo.create(committed: {'k': 'v1', 'staged': 'v1'});
    // Các text này có hash bắt đầu bằng 17: git chỉ đếm thư mục đó để quyết định dọn.
    fill(repo.temp, {for (var i = 0; i < _loose.length; i++) 'loose$i': _loose[i]});
    for (var i = 0; i < _loose.length; i++) {
      await repo.run(['hash-object', '-w', '${repo.temp}/loose$i']);
    }
    for (final MapEntry(:key, :value) in const {
      'gc.auto': '1', 'gc.autoDetach': 'false', 'gc.pruneExpire': 'now', //
      'maintenance.autoDetach': 'false', 'gc.cruftPacks': 'false',
    }.entries) {
      await repo.run(['config', key, value]);
    }
    fill(repo.root, {'k': 'ticked text', 'staged': 'only in the index'});
    await repo.run(['add', 'staged']);
    repo.delete('staged');
    final commit = await repo.commitTicked([' M k']);
    expect(commit.outcome.committed, isTrue, reason: commit.log.join('\n'));
    expect(await repo.run(['show', ':staged']), 'only in the index');
  });

  // Mỗi lệnh của index riêng: hỏng thì dừng, không commit từ một index dở dang.
  for (final command in ['read-tree', 'update-index', 'commit']) {
    test('a $command that fails on the index of its own: nothing is committed',
        () async {
      final repo = await _repo(others: true);
      repo.write('k', 'v2');
      final gitFiles = repo.gitFolder();
      _beforeGit(
          repo,
          'case " \$* " in *" $command "*) [ -n "\$GIT_INDEX_FILE" ] && '
          '{ echo "broken $command" >&2; exit 9; };; esac');
      final commit = await repo.commitTicked([' M k']);
      expect(commit.outcome.refusal, isNull);
      expect(commit.outcome.exitCode, 9);
      expect(commit.log, ['broken $command']);
      expect(await repo.commitCount(), 1);
      expect(await repo.status(), unorderedEquals(['M  k', ..._others]));
      expect(repo.gitFolder().difference(gitFiles), isEmpty);
    });
  }

  for (final hasHead in [true, false]) {
    test('an index that is left from a crash is not used, '
        '${hasHead ? 'with a commit' : 'before the first commit'}', () async {
      final repo = await GitRepo.create(committed: {if (hasHead) 'k': 'v1'});
      fill(repo.root, {'k': 'v2', 'staged': 's', 'crashed': 'c'});
      await repo.run(['add', 'staged', 'crashed']);
      File(repo.path('.git/index')).copySync(repo.path('.git/${_indexName()}'));
      await repo.run(['rm', '-q', '-f', 'crashed']);
      final commit = await repo.commitTicked([hasHead ? ' M k' : '?? k']);
      expect(commit.outcome.committed, isTrue, reason: commit.log.join('\n'));
      expect(await repo.committed(), {'k': 'v2'});
      expect(await repo.status(), ['A  staged']);
      expect(repo.gitFolder(), isNot(contains(_indexName())));
    });
  }

  group('a hook that formats the file and runs git add on it', () {
    void format(GitRepo repo) =>
        _hook(repo, 'pre-commit', 'echo formatted > k; git add k');

    test('with nothing else staged: the formatted file is committed', () async {
      final repo = await _repo(others: false);
      repo.write('k', 'v2');
      format(repo);
      final commit = await repo.commitTicked([' M k']);
      expect(await repo.committed(), {'k': 'formatted\n'});
      expect(await repo.status(), isEmpty);
      expect(commit.outcome.leftOut, isEmpty);
    });

    // Giống `git commit --only`: hook ghi vào index của commit, còn index thật vẫn giữ
    // bản đã tick. App phải nói ra là file đó còn thay đổi.
    test('with others staged: the same commit, the real index keeps the old text',
        () async {
      final repo = await _repo(others: true);
      repo.write('k', 'v2');
      format(repo);
      final commit = await repo.commitTicked([' M k']);
      expect(commit.outcome.committed, isTrue);
      expect(await repo.committed(), {'k': 'formatted\n'});
      expect(await repo.run(['show', ':k']), 'v2');
      expect(await repo.status(), unorderedEquals(['MM k', ..._others]));
      expect(commit.outcome.leftOut, ['k']);
    });
  });

  test('a linked worktree, where .git is a file', () async {
    final repo = await _repo(others: false);
    final tree = '${repo.temp}/worktree';
    await repo.run(['worktree', 'add', '-q', tree]);
    fill(tree, {'k': 'v2', 'staged': 'v2', 'n': 'n'});
    File('$tree/gone').deleteSync();
    await repo.run(['add', 'staged'], dir: tree);
    _hook(repo, 'pre-commit', 'echo "index=\$GIT_INDEX_FILE"');
    final before = await repo.run(['rev-parse', 'main']);
    final gitDir = repo.path('.git/worktrees/worktree');
    Set<String> gitFiles() => {
          for (final e in Directory(gitDir).listSync()) e.path,
        }..remove('$gitDir/COMMIT_EDITMSG');
    final files = gitFiles();

    final log = <String>[];
    final list = await GitStatusParser.load(tree);
    final outcome = await GitCommitService.commit(
        workingDir: tree,
        message: 'm',
        ticked: [for (final c in list.changes) if (c.path != 'staged') c],
        onOutput: log.add);
    expect(outcome.committed, isTrue, reason: log.join('\n'));
    expect(log, contains('index=$gitDir/${_indexName()}'));
    expect(
        await repo.run(['show', '--name-status', '--format=', 'HEAD'], dir: tree),
        'D\tgone\nM\tk\nA\tn\n');
    expect(await repo.run(['status', '--porcelain'], dir: tree), 'M  staged\n');
    expect(gitFiles(), files);
    expect(await repo.run(['rev-parse', 'main']), before);
    expect(await repo.status(), isEmpty);
  });

  test('the message arrives unchanged', () async {
    final repo = await _repo(others: true);
    repo.write('k', 'v2');
    const message = '--amend "R&D" \'x\' `id` \$(id) %PATH% ; | > y\n\n'
        '# not a comment\ntiếng Việt 한국어 \\n';
    final commit = await repo.commitTicked([' M k'], message: message);
    expect(commit.outcome.committed, isTrue, reason: commit.log.join('\n'));
    expect(await repo.run(['log', '-1', '--format=%B']), '$message\n\n');
    expect(await repo.status(), unorderedEquals(_others));
  });

  for (final format in ['sha1', 'sha256']) {
    test('before the first commit in a $format repo, a ticked file that was '
        'staged and deleted: git says that there is nothing to commit', () async {
      final repo = await GitRepo.create();
      Directory(repo.path('.git')).deleteSync(recursive: true);
      await repo.run(['init', '-q', '--object-format=$format']);
      fill(repo.root, {'n': 'n', 'b': 'b'});
      await repo.run(['add', '-A']);
      repo.delete('n');
      final commit = await repo.commitTicked(['AD n']);
      expect(commit.log.join('\n'), matches('nothing (added )?to commit'));
      expect(commit.outcome.exitCode, 1);
      expect(await repo.commitCount(), 0);
      expect(await repo.status(), ['A  b']);
    });
  }

  test('a ticked deletion in a sha256 repo, with another file staged', () async {
    final repo = await GitRepo.create();
    Directory(repo.path('.git')).deleteSync(recursive: true);
    await repo.run(['init', '-q', '--object-format=sha256']);
    await repo.commit({'gone': 'v1', 'staged': 'v1'});
    repo.delete('gone');
    repo.write('staged', 'v2');
    await repo.run(['add', 'staged']);
    await repo.expectCommit([' D gone'], {'gone': null}, left: ['M  staged']);
  });

  for (final format in ['sha1', 'sha256']) {
    test('every file of a $format repo is deleted and staged, only one ticked',
        () async {
      final repo = await GitRepo.create();
      Directory(repo.path('.git')).deleteSync(recursive: true);
      await repo.run(['init', '-q', '--object-format=$format']);
      await repo.commit({'a': 'a', 'b': 'b'});
      await repo.run(['rm', '-q', 'a', 'b']);
      await repo.expectCommit(['D  a'], {'a': null}, left: ['D  b']);
    });
  }
}
