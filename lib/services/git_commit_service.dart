import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:odoo_auto_config/services/git_process.dart';
import 'package:odoo_auto_config/services/git_pull_rebase_service.dart';
import 'package:odoo_auto_config/services/git_status_parser.dart';

/// Why nothing was committed, and nothing in the repo was changed.
enum CommitRefusal {
  /// Files with an open conflict, or a resolved one that is not ticked.
  conflicts,

  /// Staged files that are not ticked during a merge or cherry-pick, which can
  /// only be committed as a whole.
  partialMerge,

  /// Deletions that are not ticked, but something ticked has their place: a file
  /// instead of a folder, or a folder instead of a file.
  blocked,

  /// Ticked files that have no change any more, or another kind of change.
  outdated,

  /// Nothing to commit in what was ticked.
  nothing,
}

class CommitOutcome {
  final CommitRefusal? refusal;

  /// The files the [refusal] is about.
  final List<String> files;

  /// Ticked folders that were left out because there is a git repo in them.
  final List<String> nestedRepos;

  /// What was ticked and still has changes after the commit.
  final List<String> leftOut;

  /// Of the git command that failed, or 0.
  final int exitCode;

  const CommitOutcome(
      {this.refusal,
      this.files = const [],
      this.nestedRepos = const [],
      this.leftOut = const [],
      this.exitCode = 0});

  bool get committed => refusal == null && exitCode == 0;
}

/// One path of a [GitFileChange]; a rename has two.
class _Entry {
  final GitFileChange change;
  final String path;

  /// Part of the next plain `git commit`.
  final bool staged;

  /// Gone from disk.
  final bool deleted;

  /// Gone from disk, but still in the index.
  final bool toDelete;

  const _Entry(this.change, this.path,
      {required this.staged, this.deleted = false, this.toDelete = false});

  /// Differs from what is in the index.
  bool get toAdd => !deleted && change.code[1] != ' ';

  static Iterable<_Entry> of(GitFileChange change) sync* {
    yield _Entry(change, change.path,
        staged: !change.isUntracked && change.code[0] != ' ',
        deleted: change.isMissing,
        toDelete: change.isMissing && !change.isStagedDeletion);
    if (change.isRename) {
      final staged = change.code[0] == 'R';
      yield _Entry(change, change.oldPath!,
          staged: staged, deleted: true, toDelete: !staged);
    }
  }
}

/// Some paths of `git status`; one that ends with `/` stands for all below it.
class _Paths {
  final Set<String> _exact;
  final List<String> _folders;

  _Paths(Iterable<String> paths)
      : _exact = paths.toSet(),
        _folders = paths.where((path) => path.endsWith('/')).toList();

  bool get isNotEmpty => _exact.isNotEmpty;

  bool contains(String path) =>
      _exact.contains(path) || _folders.any(path.startsWith);
}

/// The one way the app commits: exactly what is ticked, whatever else is staged.
class GitCommitService {
  /// Commits the [ticked] changes, or all of them when it is null. They may come
  /// from an older `git status`: what counts is their paths.
  static Future<CommitOutcome> commit({
    required String workingDir,
    required String message,
    List<GitFileChange>? ticked,
    required void Function(String line) onOutput,
  }) async {
    final status = await GitStatusParser.load(workingDir);
    if (status.error != null) {
      onOutput(status.error!);
      return const CommitOutcome(exitCode: 128);
    }
    final root = status.root;
    final entries = status.changes.expand(_Entry.of).toList();
    final chosen = ticked == null ? [...entries] : _tickedOf(entries, ticked);

    final conflicts = [
      for (final entry in entries)
        if (entry.change.isUnmerged &&
            !(chosen.contains(entry) && await _isResolved(root, entry.change)))
          entry.path,
    ];
    if (conflicts.isNotEmpty) {
      return CommitOutcome(refusal: CommitRefusal.conflicts, files: conflicts);
    }

    final outdated = _outdated(chosen, ticked ?? const []);
    if (outdated.isNotEmpty) {
      return CommitOutcome(refusal: CommitRefusal.outdated, files: outdated);
    }

    var nestedRepos = await _removeNestedRepos(root, chosen);
    final isChosen = chosen.toSet().contains;
    final others = [
      for (final entry in entries)
        if (entry.staged && !isChosen(entry)) entry.path,
    ];
    if (others.isNotEmpty &&
        (await GitPullRebaseService.gitPathExists(root, 'MERGE_HEAD') ||
            await GitPullRebaseService.gitPathExists(
                root, 'CHERRY_PICK_HEAD'))) {
      return CommitOutcome(refusal: CommitRefusal.partialMerge, files: others);
    }
    if (chosen.isEmpty) {
      return CommitOutcome(
          refusal: CommitRefusal.nothing, nestedRepos: nestedRepos);
    }

    // Git would replace the entries in the index without a word.
    final present = {
      for (final e in chosen)
        if (!e.deleted) e.path,
    };
    final newFolders =
        _Paths(present.where((path) => path.endsWith('/')).toList());
    if (newFolders.isNotEmpty && entries.any((e) => e.deleted && !isChosen(e))) {
      present.addAll((await _untracked(root)).where(newFolders.contains));
    }
    final folders = present.expand(_parentsOf).toSet();
    final blocked = [
      for (final e in entries)
        if (e.deleted &&
            !isChosen(e) &&
            (folders.contains(e.path) ||
                _parentsOf(e.path).any(present.contains)))
          e.path,
    ];
    if (blocked.isNotEmpty) {
      return CommitOutcome(refusal: CommitRefusal.blocked, files: blocked);
    }

    CommitOutcome failed(int exitCode) =>
        CommitOutcome(exitCode: exitCode, nestedRepos: nestedRepos);

    // Deletions first: a new folder may have the name of a deleted file. Not with
    // `git add`, which fails for a file whose folder is a link now.
    final toDelete = {
      for (final e in chosen)
        if (e.toDelete) e.path,
    };
    if (toDelete.isNotEmpty) {
      final exitCode = await runGitWithInput(
          ['update-index', '--force-remove', '-z', '--stdin'],
          root: root, input: _lines(toDelete), onOutput: onOutput);
      if (exitCode != 0) return failed(exitCode);

      // Only now git lists the files of a folder that took the name of a file.
      if (ticked == null &&
          toDelete.any((path) => Directory(p.join(root, path)).existsSync())) {
        final folders = _Paths(toDelete.map((path) => '$path/'));
        final now = await GitStatusParser.load(root);
        final added = [
          for (final change in now.changes)
            if (change.isUntracked && folders.contains(change.path))
              ..._Entry.of(change),
        ];
        nestedRepos = [
          ...nestedRepos,
          ...await _removeNestedRepos(root, added),
        ];
        chosen.addAll(added);
      }
    }

    // `-u` also takes a tracked file in an ignored folder.
    for (final (args, untracked) in [
      (const ['add', '-u'], false),
      (const ['add'], true),
    ]) {
      final paths = [
        for (final e in chosen)
          if (e.toAdd && e.change.isUntracked == untracked)
            // Else `[x]` is a pattern.
            ':(literal)${e.path}',
      ];
      if (paths.isEmpty) continue;
      final exitCode = await runGitWithInput(
          [...args, '--pathspec-from-file=-', '--pathspec-file-nul'],
          root: root, input: _lines(paths), onOutput: onOutput);
      if (exitCode != 0) return failed(exitCode);
    }

    final exitCode = others.isEmpty
        ? await runGitWithInput(['commit', '-m', message],
            root: root, onOutput: onOutput)
        : await _commitOnly(root, chosen, message, onOutput);
    if (exitCode != 0) return failed(exitCode);

    final chosenPaths = _Paths(chosen.expand((e) => [e.path, '${e.path}/']));
    var after = const <GitFileChange>[];
    try {
      final now = await GitStatusParser.load(root);
      if (now.error != null) onOutput(now.error!);
      after = now.changes;
    } catch (e) {
      // The commit exists: thrown on, the caller would make a second one.
      onOutput('$e');
    }
    return CommitOutcome(nestedRepos: nestedRepos, leftOut: [
      for (final change in after)
        if (chosenPaths.contains(change.path) &&
            !nestedRepos.contains(change.path))
          change.path,
    ]);
  }

  /// Commits the staged state of [chosen] and nothing else that is staged.
  ///
  /// Not with `git commit --only`: that reads the paths from disk again, so a
  /// file that was only removed from git (`git rm --cached .env`) would be
  /// committed with its present content. Instead the commit is made from an index
  /// of its own.
  static Future<int> _commitOnly(String root, List<_Entry> chosen,
      String message, void Function(String line) onOutput) async {
    final gitDir = await runGit(['rev-parse', '--absolute-git-dir'],
        workingDir: root,
        stdoutEncoding: const Utf8Codec(allowMalformed: true));
    final index = File(p.join(
        (gitDir.stdout as String).replaceFirst(RegExp(r'\r?\n$'), ''),
        'odoo-auto-config-index-$pid'));
    final environment = {'GIT_INDEX_FILE': index.path};

    final head = await runGit(['rev-parse', '--quiet', '--verify', 'HEAD'],
        workingDir: root);
    final staged = await runGit(['ls-files', '--stage', '-z'],
        workingDir: root,
        stdoutEncoding: const Utf8Codec(allowMalformed: true));
    if (staged.exitCode != 0) {
      onOutput((staged.stderr as String).trim());
      return staged.exitCode;
    }
    final wanted = _Paths(chosen.map((e) => e.path));
    // `<mode> <object> <stage>\t<path>`, which `update-index` reads as it is.
    final present = {
      for (final line in (staged.stdout as String).split('\x00'))
        if (line.isNotEmpty) line.substring(line.indexOf('\t') + 1): line,
    };
    // Mode 0 removes a path. An object id has 40 or, with sha256, 64 characters.
    final anObject = head.exitCode == 0
        ? (head.stdout as String).trim()
        : present.values.firstOrNull?.split(' ')[1];
    final noObject = '0' * (anObject?.length ?? 40);
    final changes = [
      for (final e in chosen)
        if (!present.containsKey(e.path) && !e.path.endsWith('/'))
          '0 $noObject\t${e.path}',
      for (final MapEntry(key: path, value: line) in present.entries)
        if (wanted.contains(path)) line,
    ];

    try {
      for (final (args, input) in [
        // Also drops what a crash left in the file.
        (['read-tree', head.exitCode == 0 ? 'HEAD' : '--empty'], ''),
        (
          const ['update-index', '-z', '--add', '--remove', '--index-info'],
          _lines(changes),
        ),
        (
          // The clean-up would not see the files that stay staged.
          [
            ...['-c', 'gc.auto=0', '-c', 'maintenance.auto=false'],
            ...['commit', '-m', message],
          ],
          '',
        ),
      ]) {
        final exitCode = await runGitWithInput(args,
            root: root,
            input: input,
            environment: environment,
            onOutput: onOutput);
        if (exitCode != 0) return exitCode;
      }
      return 0;
    } finally {
      if (index.existsSync()) index.deleteSync();
    }
  }

  /// `a/b/c` → `a`, `a/b`. A folder (`a/b/`) is among its own.
  static Iterable<String> _parentsOf(String path) sync* {
    for (var i = path.indexOf('/'); i >= 0; i = path.indexOf('/', i + 1)) {
      yield path.substring(0, i);
    }
  }

  static String _lines(Iterable<String> lines) =>
      lines.map((line) => '$line\x00').join();

  /// The entries the user ticked: the same path, and still there or still gone.
  /// A ticked folder stands for the new files in it, never for a deletion.
  static List<_Entry> _tickedOf(
      List<_Entry> entries, List<GitFileChange> ticked) {
    final old = ticked.expand(_Entry.of).toList();
    final gone = {
      for (final e in old)
        if (e.deleted) e.path,
    };
    final present = _Paths(old.where((e) => !e.deleted).map((e) => e.path));
    return [
      for (final e in entries)
        if (e.deleted ? gone.contains(e.path) : present.contains(e.path)) e,
    ];
  }

  static List<String> _outdated(
      List<_Entry> chosen, List<GitFileChange> ticked) {
    final now = {for (final e in chosen) (e.path, e.deleted)};
    return [
      for (final e in ticked.expand(_Entry.of))
        if (!now.contains((e.path, e.deleted)) &&
            !(e.change.isFolder &&
                now.any((n) => !n.$2 && n.$1.startsWith(e.path))))
          e.path,
    ];
  }

  /// Takes the folders with a repo inside out of [chosen] and returns them.
  static Future<List<String>> _removeNestedRepos(
      String root, List<_Entry> chosen) async {
    // Git calls it a changed type when a repo replaced a tracked file.
    final nested = {
      for (final e in chosen)
        if (e.toAdd &&
            e.change.code[1] == 'T' &&
            Directory(p.join(root, e.path)).existsSync() &&
            !Link(p.join(root, e.path)).existsSync())
          e.path,
    };
    if (chosen.any((e) => e.change.isUntracked && e.change.isFolder)) {
      nested.addAll(await _foldersWithRepo(root, chosen));
    }
    chosen.removeWhere((e) => nested.contains(e.path) && !e.deleted);
    return nested.toList();
  }

  /// All new files, one by one. A repo inside is one entry that ends with `/`.
  static Future<List<String>> _untracked(String root) async {
    final result = await runGit(
        ['ls-files', '--others', '--exclude-standard', '-z'],
        workingDir: root,
        stdoutEncoding: const Utf8Codec(allowMalformed: true));
    return (result.stdout as String).split('\x00');
  }

  static Future<Iterable<String>> _foldersWithRepo(
      String root, List<_Entry> chosen) async {
    final repos =
        (await _untracked(root)).where((path) => path.endsWith('/')).toList();
    return [
      for (final e in chosen)
        if (e.change.isUntracked &&
            e.change.isFolder &&
            repos.any((repo) => repo.startsWith(e.path)))
          e.path,
    ];
  }

  /// A text file changed on both sides, without conflict markers. For all other
  /// conflicts (binary, deleted on one side) git keeps one version, and nothing
  /// shows whether the user has looked at it.
  static Future<bool> _isResolved(String root, GitFileChange change) async {
    if (change.code != 'UU' && change.code != 'AA') return false;
    final path = p.join(root, change.path);
    if (await FileSystemEntity.type(path, followLinks: false) !=
        FileSystemEntityType.file) {
      return false;
    }
    // Only a merge as text writes markers.
    if (!const {'unspecified', 'set', 'text', 'union'}
        .contains(await _attribute(root, change.path, 'merge'))) {
      return false;
    }
    final size = int.tryParse(
            await _attribute(root, change.path, 'conflict-marker-size')) ??
        7;
    // Git takes 7 for a size below 1.
    final n = size > 0 && size < 7 ? size : 7;
    final bytes = await File(path).readAsBytes();
    return !bytes.contains(0) &&
        !RegExp('^(<{$n,}|>{$n,}|\\|{$n,})( |\\r?\$)', multiLine: true)
            .hasMatch(latin1.decode(bytes));
  }

  static Future<String> _attribute(
      String root, String path, String name) async {
    // `<path>: <name>: <value>`
    final result =
        await runGitOnFile(['check-attr', name], file: path, root: root);
    return (result.stdout as String).trim().split(' ').last;
  }
}
