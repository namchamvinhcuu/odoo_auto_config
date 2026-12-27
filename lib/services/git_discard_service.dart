import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:odoo_auto_config/services/git_process.dart';
import 'package:odoo_auto_config/services/git_status_parser.dart';

class DiscardOutcome {
  final List<String> restored = [];
  final List<String> deleted = [];

  /// Folders that are still there because of the ignored files in them.
  final List<String> kept = [];
  final List<String> errors = [];

  bool get hasError => errors.isNotEmpty;
}

/// Discard uncommitted changes for a set of files in a single repo.
///
/// Behavior:
///   - In the last commit: restored from it, staged and unstaged changes alike.
///   - Not in the last commit (untracked, staged new file, new name of a rename):
///     permanently deleted from disk. Ignored files in an untracked folder stay.
///   - An untracked folder that holds a git repo is refused: its commits may
///     exist nowhere else. So is anything that would overwrite another file, and
///     an entry that is not in the present `git status` any more.
///
/// Destructive and NOT recoverable. Callers must confirm with the user first.
class GitDiscardService {
  /// [root] is the folder the paths are relative to, see [GitStatus]. One entry
  /// that fails does not stop the others.
  static Future<DiscardOutcome> discard({
    required String root,
    required List<GitFileChange> items,
  }) async {
    final outcome = DiscardOutcome();
    final now = await GitStatusParser.load(root);
    if (now.error != null) {
      outcome.errors.add(now.error!);
      return outcome;
    }
    // What is new first: it may be at the place of a file to restore.
    final ordered = [
      ...items.where((i) => i.isUntracked),
      ...items.where((i) => !i.isUntracked && i.isNew),
      ...items.where((i) => !i.isNew),
    ];
    for (final item in ordered) {
      if (!now.changes.any(item.isSameAs)) {
        outcome.errors
            .add('${item.path}: skipped, changed since the list was read');
        continue;
      }
      try {
        final error = item.isUntracked
            ? await _deleteUntracked(root, item, outcome)
            : await _discardTracked(root, item, outcome);
        if (error != null) outcome.errors.add('${item.path}: $error');
      } catch (e) {
        outcome.errors.add('${item.path}: $e');
      }
    }
    return outcome;
  }

  static Future<String?> _deleteUntracked(
      String root, GitFileChange item, DiscardOutcome outcome) async {
    final type = _typeOf(root, item.path);
    if (type == FileSystemEntityType.notFound) return 'not found';
    if (type == FileSystemEntityType.directory) {
      final repo = await _repoInside(Directory(p.join(root, item.path)));
      if (repo != null) {
        return 'not deleted, there is a git repository in it: $repo';
      }
    }
    final error = await _git(root, ['clean', '-f', '-d'], item.path);
    if (error != null) return error;
    switch (_typeOf(root, item.path)) {
      case FileSystemEntityType.notFound:
        outcome.deleted.add(item.path);
      case FileSystemEntityType.directory:
        outcome.kept.add(item.path);
      default:
        return 'git did not delete it';
    }
    return null;
  }

  static Future<String?> _discardTracked(
      String root, GitFileChange item, DiscardOutcome outcome) async {
    final type = _typeOf(root, item.path);
    if (type == FileSystemEntityType.directory) {
      return 'not discarded, it is a submodule or a folder now';
    }
    // Git replaces whatever is in the way of a restored file, and deletes
    // through a link to a folder: refuse before anything is changed.
    final oldPath = item.isRename ? item.oldPath! : null;
    final inTheWay = _parentInTheWay(root, item.path) ??
        (oldPath == null
            ? null
            : _parentInTheWay(root, oldPath, except: item.path)) ??
        (oldPath != null && !_isSameFile(root, oldPath, item.path)
            ? _existing(root, oldPath)
            : null) ??
        (item.isMissing ? _existing(root, item.path) : null);
    if (inTheWay != null) {
      return 'not discarded, there is another file at $inTheWay';
    }
    if (oldPath != null) {
      // After `git add -N` the old name may only be staged, never committed, or
      // have been a folder.
      final committed =
          await runGitOnFile(['ls-tree', 'HEAD'], file: oldPath, root: root);
      if (!RegExp(r'^\d+ blob ').hasMatch(committed.stdout as String)) {
        return 'not discarded, $oldPath is not in the last commit';
      }
    }
    // The new name goes first: it can be at the place of the old one.
    if (item.isNew) {
      final error = await _git(root, ['rm', '-q', '-f'], item.path);
      if (error != null) return error;
      outcome.deleted.add(item.path);
    }
    for (final path in [?oldPath, if (!item.isNew) item.path]) {
      final error = await _git(root, ['checkout', 'HEAD'], path);
      if (error != null) return error;
      outcome.restored.add(path);
    }
    return null;
  }

  static String? _existing(String root, String path) =>
      _typeOf(root, path) == FileSystemEntityType.notFound ? null : path;

  /// The first parent of [path] that exists but is no real folder. [except] is
  /// deleted before [path] is written.
  static String? _parentInTheWay(String root, String path, {String? except}) {
    final parts = path.split('/');
    for (var i = 1; i < parts.length; i++) {
      final parent = parts.take(i).join('/');
      final type = _typeOf(root, parent);
      if (parent == except || type == FileSystemEntityType.notFound) return null;
      if (type != FileSystemEntityType.directory) return parent;
    }
    return null;
  }

  /// Two spellings of one file, on a disk that ignores upper and lower case.
  static bool _isSameFile(String root, String a, String b) =>
      a.toLowerCase() == b.toLowerCase() &&
      _existing(root, a) != null &&
      _existing(root, b) != null &&
      FileSystemEntity.identicalSync(p.join(root, a), p.join(root, b));

  /// Runs git on one literal path. Returns why it failed, or null.
  static Future<String?> _git(
      String root, List<String> command, String path) async {
    final result = await runGitOnFile(command, file: path, root: root);
    if (result.exitCode == 0) return null;
    final stderr = (result.stderr as String).trim();
    return stderr.isEmpty
        ? 'git ${command.first} failed (exit ${result.exitCode})'
        : stderr;
  }

  /// A broken link is there too.
  static FileSystemEntityType _typeOf(String root, String path) =>
      FileSystemEntity.typeSync(p.normalize(p.join(root, path)),
          followLinks: false);

  /// Path of the first repo in [dir], itself included: a `.git` entry (also a
  /// file, for a worktree or submodule) or a bare repo. Throws when a folder
  /// cannot be listed, so an unreadable one is not deleted.
  static Future<String?> _repoInside(Directory dir) async {
    final entries = await dir.list(followLinks: false).toList();
    final names = {for (final e in entries) p.basename(e.path)};
    if (names.contains('.git') ||
        names.containsAll(const ['HEAD', 'objects', 'refs'])) {
      return p.normalize(dir.path);
    }
    for (final sub in entries.whereType<Directory>()) {
      final repo = await _repoInside(sub);
      if (repo != null) return repo;
    }
    return null;
  }
}
