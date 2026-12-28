import 'dart:convert';

import 'package:odoo_auto_config/services/git_branch_service.dart';
import 'package:odoo_auto_config/services/git_process.dart';

/// What the two pull request dialogs need to know from git and `gh`.
class PullRequestService {
  static final _url = RegExp(r'https://[^\s/]+/[^\s/]+/[^\s/]+/pull/\d+');

  /// The pull request a line of `gh` names, if any. Not just any link: a refusal
  /// names one too (`HTTP 401: Bad credentials (https://api.github.com/graphql)`).
  static String? urlIn(String line) => _url.firstMatch(line)?.group(0);

  /// The branches of origin that [branch] can be merged into, and the one to
  /// offer first: main, master, dev, else the default branch of origin.
  static Future<({List<String> branches, String base})> bases(
    String workingDir,
    String branch,
  ) async {
    final all = await GitBranchService.isShallow(workingDir)
        ? await _askOrigin(workingDir)
        : await _stored(workingDir);
    final usual = ['main', 'master', 'dev', ?all.head];
    final branches = all.branches.where((name) => name != branch).toList()
      ..sort();
    return (
      branches: branches,
      base: usual.firstWhere(
        branches.contains,
        orElse: () => branches.isEmpty ? 'main' : branches.first,
      ),
    );
  }

  static Future<({List<String> branches, String? head})> _stored(
    String workingDir,
  ) async {
    const prefix = 'refs/remotes/origin/';
    final result = await runGit(
      ['for-each-ref', '--format=%(refname) %(symref)', prefix],
      workingDir: workingDir,
      shell: false,
    );
    final branches = <String>[];
    String? head;
    if (result.exitCode == 0) {
      for (final line in LineSplitter.split(result.stdout as String)) {
        final [ref, target] = line.split(' ');
        if (target.startsWith(prefix)) {
          head = target.substring(prefix.length);
        } else {
          branches.add(ref.substring(prefix.length));
        }
      }
    }
    return (branches: branches, head: head);
  }

  /// A shallow clone only stores the branch it was made from.
  static Future<({List<String> branches, String? head})> _askOrigin(
    String workingDir,
  ) async {
    const prefix = 'refs/heads/';
    final result = await runGit(
      ['ls-remote', '--symref', 'origin', 'HEAD', '$prefix*'],
      workingDir: workingDir,
      shell: false,
    );
    if (result.exitCode != 0) return _stored(workingDir);
    final branches = <String>[];
    String? head;
    for (final line in LineSplitter.split(result.stdout as String)) {
      final [value, ref] = line.split('\t');
      if (value.startsWith('ref: $prefix')) {
        head = value.substring('ref: $prefix'.length);
      } else if (ref.startsWith(prefix)) {
        branches.add(ref.substring(prefix.length));
      }
    }
    return (branches: branches, head: head);
  }

  /// How many commits HEAD has that [base] on origin does not have, null when
  /// that could not be counted. A shallow clone lacks the history it takes, and
  /// getting it can be a very large download.
  static Future<int?> countNew(String workingDir, String base) async {
    if (await GitBranchService.isShallow(workingDir)) return null;
    final onOrigin = 'refs/remotes/origin/$base';
    await runGit(
      [
        'fetch',
        '--quiet',
        '--refmap=',
        'origin',
        '+refs/heads/$base:$onOrigin',
      ],
      workingDir: workingDir,
      shell: false,
    );
    final result = await runGit(
      ['rev-list', '--count', '$onOrigin..HEAD'],
      workingDir: workingDir,
      shell: false,
    );
    return result.exitCode == 0
        ? int.tryParse((result.stdout as String).trim())
        : null;
  }
}
