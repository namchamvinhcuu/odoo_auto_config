// Commit qua `GitCommitService` trên repo thật, rồi so commit với đúng những gì đã tick.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/services/git_commit_service.dart';
import 'package:odoo_auto_config/services/git_status_parser.dart';
import 'package:path/path.dart' as p;

import 'git_repo.dart';

/// Kết quả một lần commit và các dòng git đã in.
typedef Commit = ({CommitOutcome outcome, List<String> log});

extension CommitChecks on GitRepo {
  /// Danh sách mà dialog đang hiện, theo `XY path` hoặc `XY cũ → mới`.
  Future<Map<String, GitFileChange>> list() async {
    final status = await GitStatusParser.load(root);
    expect(status.error, isNull);
    return {for (final c in status.changes) '${c.code} ${c.label}': c};
  }

  /// Commit các dòng [ticked] của [from] (mặc định: danh sách lúc này), hoặc mọi thứ
  /// khi [ticked] là null.
  Future<Commit> commitTicked(List<String>? ticked,
      {Map<String, GitFileChange>? from,
      String? dir,
      String message = 'm'}) async {
    final log = <String>[];
    List<GitFileChange>? changes;
    if (ticked != null) {
      final rows = from ?? await list();
      expect(rows.keys, containsAll(ticked));
      changes = [for (final row in ticked) rows[row]!];
    }
    final outcome = await GitCommitService.commit(
        workingDir: dir ?? root,
        message: message,
        ticked: changes,
        onOutput: log.add);
    return (outcome: outcome, log: log);
  }

  /// Những gì commit cuối đã đổi: path → nội dung mới, null khi bị xóa. Link, submodule
  /// và file chạy được có mode đứng trước nội dung.
  Future<Map<String, String?>> committed() async {
    final fields = (await run([
      'diff-tree', '-r', '--diff-merges=first-parent', '--root', '--no-renames', //
      '--no-commit-id', '--raw', '--no-abbrev', '-z', 'HEAD',
    ]))
        .split('\x00');
    final result = <String, String?>{};
    for (var i = 0; i + 1 < fields.length; i += 2) {
      final [_, mode, _, blob, _] = fields[i].split(' ');
      result[fields[i + 1]] = switch (mode) {
        '000000' => null,
        '160000' => '160000',
        _ => '${mode == '100644' ? '' : '$mode '}'
            '${await run(['cat-file', 'blob', blob])}',
      };
    }
    return result;
  }

  Future<int> commitCount() async =>
      int.parse(await run(['rev-list', '--count', '--all']));

  /// Các dòng của index, trừ những path trong [touched].
  Future<List<String>> _indexWithout(Set<String> touched) async => [
        for (final line in (await run(['ls-files', '-s', '-z'])).split('\x00'))
          if (!touched.contains(line.split('\t').last)) line,
      ];

  /// Những gì nằm ngay trong `.git`, để thấy file tạm bị bỏ quên.
  Set<String> gitFolder() => {
        for (final entity in Directory(path('.git')).listSync())
          p.basename(entity.path),
      }..removeAll(const ['index', 'COMMIT_EDITMSG', 'logs']);

  /// Commit [ticked] phải chứa đúng [contents], để lại đúng [left] trong
  /// `git status`, và không đụng tới đĩa hay phần index của các file khác. [leftOut]:
  /// những gì app phải nói là đã tick mà chưa được commit hết.
  Future<Commit> expectCommit(
      List<String>? ticked, Map<String, String?> contents,
      {List<String> left = const [],
      List<String> nested = const [],
      List<String> leftOut = const [],
      Map<String, GitFileChange>? from,
      String? dir}) async {
    final disk = files();
    final gitFiles = gitFolder();
    final rows = from ?? await list();
    final touched = {
      ...contents.keys,
      for (final row in ticked ?? rows.keys) ...[
        rows[row]!.path,
        ?rows[row]!.oldPath,
      ],
    };
    final index = await _indexWithout(touched);
    final count = await commitCount();
    final commit = await commitTicked(ticked, from: rows, dir: dir);
    expect(commit.outcome.refusal, isNull, reason: '${commit.outcome.files}');
    expect(commit.outcome.exitCode, 0, reason: commit.log.join('\n'));
    expect(commit.outcome.committed, isTrue);
    expect(commit.outcome.nestedRepos, nested);
    expect(commit.outcome.leftOut, leftOut);
    // Git in câu này khi app đưa cho nó một path không hợp lệ.
    expect(commit.log, everyElement(isNot(contains('Ignoring path'))));
    expect(await committed(), contents);
    expect(await commitCount(), greaterThan(count));
    expect((await list()).keys, unorderedEquals(left), reason: 'còn lại');
    expect(await _indexWithout(touched), index, reason: 'index');
    expect(files(), disk, reason: 'đĩa');
    expect(gitFolder().difference(gitFiles), isEmpty, reason: 'file tạm');
    return commit;
  }

  /// Commit [ticked] phải bị từ chối vì [files], và không gì được đổi.
  Future<void> expectRefused(
      List<String>? ticked, CommitRefusal refusal, List<String> files,
      {List<String> nested = const [],
      Map<String, GitFileChange>? from}) async {
    final before = await state();
    final commit = await commitTicked(ticked, from: from);
    expect(await state(), before, reason: 'phải còn nguyên');
    expect(commit.outcome.refusal, refusal);
    expect(commit.outcome.files, unorderedEquals(files));
    expect(commit.outcome.nestedRepos, nested);
    expect(commit.outcome.leftOut, isEmpty);
    expect(commit.outcome.committed, isFalse);
    expect(commit.log, isEmpty);
  }
}
