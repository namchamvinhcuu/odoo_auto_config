import 'dart:convert';
import 'dart:io';

import 'package:odoo_auto_config/services/git_process.dart';
import 'package:path/path.dart' as p;

enum ModuleGitState {
  /// Not a git repo yet.
  none,

  /// A publish by this app that did not get through, safe to go on with.
  unfinished,

  /// Somebody's repo, a submodule or a worktree: publishing would commit its
  /// pending work and point it at another remote.
  other,
}

/// What publishing a module of `addons/` needs to know about its folder.
class ModulePublishService {
  static const commitMessage = 'Initial commit';

  /// Throws a [FileSystemException] for a folder that cannot be entered.
  /// [remoteUrl] is where the module would be published.
  static Future<ModuleGitState> stateOf(
    String modulePath,
    String remoteUrl,
  ) async {
    final gitPath = p.join(modulePath, '.git');
    // `type` says "not found" for a folder that cannot be entered, this throws.
    if (!await Directory(gitPath).exists()) {
      final type = await FileSystemEntity.type(gitPath, followLinks: false);
      return type == FileSystemEntityType.notFound
          ? ModuleGitState.none
          : ModuleGitState.other;
    }

    // The app only leaves one branch, its own commits and its own origin.
    final refs = await _git(modulePath, ['for-each-ref', '--format=%(refname)']);
    if (refs == null || refs.length > 1) return ModuleGitState.other;
    if (refs.any((ref) => !ref.startsWith('refs/heads/'))) {
      return ModuleGitState.other;
    }
    // Not `git remote -v`: it also shows what the user's own config adds, and
    // addresses as that config rewrites them (`insteadOf`).
    final config = await _git(modulePath, ['config', '--local', '--list']);
    if (config == null) return ModuleGitState.other;
    final remotes = config
        .where(RegExp(r'^remote\..*url=').hasMatch)
        .map(withoutUserInfo);
    if (remotes.any((remote) => remote != 'remote.origin.url=$remoteUrl')) {
      return ModuleGitState.other;
    }
    if (refs.isEmpty) return ModuleGitState.unfinished;

    // The app sets origin right after the commit: a commit without one is
    // somebody's own, whatever its message says.
    final head = await _git(modulePath, ['symbolic-ref', '-q', 'HEAD']);
    if (remotes.isEmpty || head?.single != refs.single) {
      return ModuleGitState.other;
    }
    final subjects =
        await _git(modulePath, ['log', '--format=%s', refs.single, '--']);
    // A hook may have added something to the message.
    return subjects != null && subjects.every((s) => s.contains(commitMessage))
        ? ModuleGitState.unfinished
        : ModuleGitState.other;
  }

  /// Whether the last try already committed everything that is staged now.
  static Future<bool> nothingToCommit(String modulePath) async =>
      await _git(modulePath, ['rev-parse', '-q', '--verify', 'HEAD']) != null &&
      await _git(modulePath, ['diff', '--cached', '--quiet']) != null;

  /// The lines git prints, null when it fails.
  static Future<List<String>?> _git(
    String modulePath,
    List<String> args,
  ) async {
    final result = await runGit(
      // Without it a broken `.git` makes git take the repo around the module.
      ['--git-dir=.git', ...args],
      workingDir: modulePath,
      shell: false,
    );
    if (result.exitCode != 0) return null;
    return LineSplitter.split((result.stdout as String).trimRight()).toList();
  }
}
