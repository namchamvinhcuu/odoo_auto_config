import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:odoo_auto_config/services/git_process.dart';

/// One entry of `git status --porcelain -z`.
class GitFileChange {
  /// The two letters: index, then working tree (` M`, `??`, `R `, `UU`, ...).
  final String code;

  /// Relative to the top folder of the repo. A folder ends with `/`.
  final String path;

  /// Where a renamed or copied file comes from.
  final String? oldPath;

  const GitFileChange(this.code, this.path, {this.oldPath});

  String get status => code.trim();

  bool get isUntracked => code == '??';

  bool get isFolder => path.endsWith('/');

  bool get isRename => !isUnmerged && code.contains('R');

  bool get isUnmerged =>
      const {'DD', 'AU', 'UD', 'UA', 'DU', 'AA', 'UU'}.contains(code);

  /// [path] is not in the last commit: discarding it deletes the file.
  bool get isNew => isUnmerged
      ? const {'DD', 'UA', 'DU'}.contains(code)
      : isUntracked || !code.startsWith('D') && code.contains(RegExp('[ARC]'));

  /// The deletion is already in the index: `git add` finds nothing there.
  bool get isStagedDeletion => code == 'D ';

  /// The file is gone from disk; what is at [path] now is something else.
  bool get isMissing => !isUnmerged && (isStagedDeletion || code[1] == 'D');

  bool isSameAs(GitFileChange other) =>
      code == other.code && path == other.path && oldPath == other.oldPath;

  String get label => oldPath == null ? path : '$oldPath → $path';
}

/// The changes of a repo. [error] is set when git could not list them.
typedef GitStatus = ({
  /// The folder the paths are relative to.
  String root,
  List<GitFileChange> changes,
  String? error,
});

class GitStatusParser {
  static Future<GitStatus> load(String workingDir) async {
    // The project may be a folder inside a repo.
    final top = await _git(['rev-parse', '--show-toplevel'], workingDir);
    if (top.error != null) {
      return (root: workingDir, changes: <GitFileChange>[], error: top.error);
    }
    // With a broken .git here git goes on to a repo around this folder, and its
    // files are not what the user opened.
    if (FileSystemEntity.typeSync(p.join(workingDir, '.git')) !=
        FileSystemEntityType.notFound) {
      final prefix = await _git(['rev-parse', '--show-prefix'], workingDir);
      if (prefix.output.trim().isNotEmpty) {
        return (
          root: workingDir,
          changes: <GitFileChange>[],
          error: 'the .git in $workingDir is not a valid repository',
        );
      }
    }
    final status = await _git(['status', '--porcelain', '-z'], workingDir);
    return (
      root: top.output.replaceFirst(RegExp(r'\r?\n$'), ''),
      changes: parse(status.output),
      error: status.error,
    );
  }

  static Future<({String output, String? error})> _git(
      List<String> args, String workingDir) async {
    final result = await runGit(args,
        workingDir: workingDir,
        // Git writes file names in UTF-8, on Windows too.
        stdoutEncoding: const Utf8Codec(allowMalformed: true));
    if (result.exitCode == 0) {
      return (output: result.stdout as String, error: null);
    }
    final stderr = (result.stderr as String).trim();
    return (
      output: '',
      error: stderr.isEmpty
          ? 'git ${args.first} failed (exit ${result.exitCode})'
          : stderr,
    );
  }

  /// With `-z` names are neither quoted nor escaped, and a rename is followed
  /// by its old path as an entry of its own.
  static List<GitFileChange> parse(String output) {
    final changes = <GitFileChange>[];
    final fields = output.split('\x00').iterator;
    while (fields.moveNext()) {
      final field = fields.current;
      if (field.length < 4) continue;
      final code = field.substring(0, 2);
      final moved = code.contains(RegExp('[RC]')) && fields.moveNext();
      changes.add(GitFileChange(code, field.substring(3),
          oldPath: moved ? fields.current : null));
    }
    return changes;
  }
}
