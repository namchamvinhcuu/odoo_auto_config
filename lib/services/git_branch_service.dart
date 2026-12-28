import 'dart:convert';
import 'dart:io';
import 'package:odoo_auto_config/services/git_process.dart';
import 'package:odoo_auto_config/services/git_pull_rebase_service.dart';
import 'package:odoo_auto_config/services/platform_service.dart';
import 'package:odoo_auto_config/services/storage_service.dart';

/// Result of a git operation: success flag + combined output message.
typedef GitResult = ({bool success, String output});

/// Result of loading branches from a git repository.
typedef BranchesResult = ({
  List<String> local,
  List<String> remote,
  String current,
  int changedFiles,
  int behindRemote,
  int aheadRemote,
  bool hasUpstream,

  /// A shallow clone that only follows the branch it was cloned with.
  bool onlyClonedBranch,
});

/// Divergence of the current branch against its upstream.
///
/// [hasUpstream] false means there is no usable upstream ref — none configured,
/// detached HEAD, or the ref was pruned away. In that case both counts are `0`,
/// which is a real value and not "unknown".
typedef UpstreamDivergence = ({int ahead, int behind, bool hasUpstream});

/// Local-only git status of a working dir: no network, fast.
typedef LocalGitStatus = ({String branch, int changedFiles});

/// Result of refreshing the remote-tracking ref and re-measuring divergence.
///
/// [fetchFailed] is reported separately from the counts on purpose: a failed
/// fetch leaves the remote-tracking ref stale, so `behind: 0` means "nothing new
/// that we know of", not "up to date". The UI must warn instead of showing a
/// confident zero.
typedef FetchedDivergence = ({bool fetchFailed, UpstreamDivergence divergence});

/// A local branch whose upstream is gone. [sha] is the commit it was on and
/// [unpushed] the number of its commits that are on no remote, null when that
/// could not be counted.
typedef StaleBranch = ({String name, String sha, int? unpushed});

/// Result of looking for stale branches. [error]: the look did not work, so an
/// empty list does not mean that there are none.
typedef StaleBranchesResult = ({List<StaleBranch> branches, String? error});

/// What deleting a branch here and on origin would lose: [onlyCopies] is the
/// number of commits that no other branch or tag has. With an [error] that is not
/// known. The hashes are the ones that were counted, null when there is none.
typedef DeleteCheck = ({
  int onlyCopies,
  String? error,
  String? localSha,
  String? remoteSha,
});

/// Result of merging branches.
typedef MergeResult = ({bool success, String output, String currentBranch});

enum HeadProblemKind {
  /// HEAD is on another branch than the one on screen.
  otherBranch,

  /// HEAD is on no branch.
  detached,

  /// A rebase, `git am`, merge, cherry-pick, revert or conflict is not finished.
  busy,
}

/// Why nothing was done: the repo is not on the branch the user sees.
class HeadProblem implements Exception {
  final HeadProblemKind kind;
  final String expected;

  /// The branch HEAD is on, empty when it is on none.
  final String actual;

  const HeadProblem(this.kind, {required this.expected, this.actual = ''});

  @override
  String toString() =>
      'HeadProblem(${kind.name}, expected: $expected, actual: $actual)';
}

typedef _Refspec = ({String raw, String source, String target});

/// Stateless service for common git branch operations.
/// Handles only git commands — UI (dialogs, setState) stays in the caller.
class GitBranchService {
  /// The branch HEAD is on, also before its first commit; null when it is on
  /// none. Not with `--short`: that says `heads/x` when a tag is called `x` too.
  static Future<String?> headBranch(String workingDir) async {
    final result = await runGit(
      ['symbolic-ref', '-q', 'HEAD'],
      workingDir: workingDir,
    );
    const prefix = 'refs/heads/';
    final ref = (result.stdout as String).trim();
    return result.exitCode == 0 && ref.startsWith(prefix)
        ? ref.substring(prefix.length)
        : null;
  }

  /// Throws a [HeadProblem] unless HEAD is on [branch], the one the user sees: it
  /// may have been switched in a terminal since. Call it right before anything
  /// that works on "the current branch".
  ///
  /// [idle]: the repo must not be in the middle of a merge or rebase either.
  static Future<void> requireHead(
    String workingDir,
    String branch, {
    bool idle = false,
  }) async {
    final actual = await headBranch(workingDir);
    // First, because a rebase also detaches HEAD.
    if (idle && await GitPullRebaseService.isBusy(workingDir)) {
      throw HeadProblem(HeadProblemKind.busy,
          expected: branch, actual: actual ?? '');
    }
    if (actual == null) {
      throw HeadProblem(HeadProblemKind.detached, expected: branch);
    }
    if (actual != branch) {
      throw HeadProblem(HeadProblemKind.otherBranch,
          expected: branch, actual: actual);
    }
  }

  static Future<bool> isShallow(String workingDir) async {
    final result = await runGit(
      ['rev-parse', '--is-shallow-repository'],
      workingDir: workingDir,
    );
    return (result.stdout as String).trim() == 'true';
  }

  /// What `git fetch origin` fetches and where it is stored. [_Refspec.source] of
  /// an exclusion starts with `^`; without a target nothing is stored.
  static Future<List<_Refspec>> _fetchRefspecs(String workingDir) async {
    final result = await runGit(
      ['config', '--get-all', _fetchKey],
      workingDir: workingDir,
    );
    if (result.exitCode != 0) return const [];
    return [
      for (final line in LineSplitter.split(result.stdout as String))
        if (line.trim() case final raw when raw.isNotEmpty) _parseRefspec(raw),
    ];
  }

  static _Refspec _parseRefspec(String raw) {
    final [source, ...target] =
        (raw.startsWith('+') ? raw.substring(1) : raw).split(':');
    return (raw: raw, source: source, target: target.join(':'));
  }

  static const _fetchKey = 'remote.origin.fetch';
  static final _allBranches =
      _parseRefspec('+refs/heads/*:refs/remotes/origin/*');

  static const _onOrigin = 'refs/remotes/origin/';

  /// Fetches only [branch], written as a pattern: git refuses every fetch and pull
  /// once a branch that is named plainly is gone from origin. The place of the `*`
  /// lets nearly no other branch match, and the server only has to list what starts
  /// with `refs/h`, not every pull request. `threads/<branch>` does match and is
  /// stored a second time, below `refs/remotes/eads/`.
  static _Refspec _onlyBranch(String branch) =>
      _parseRefspec('+refs/h*eads/$branch:refs/remotes/*origin/$branch');

  static bool _same(_Refspec a, _Refspec b) =>
      a.source == b.source && a.target == b.target;

  /// Let origin fetch all remote branches, also in a repo cloned with
  /// `--single-branch`. Keeps what the user configured, except that a branch named
  /// plainly is covered by the full refspec or written as [_onlyBranch].
  ///
  /// Not in a shallow clone: that would download the history of every branch.
  static Future<void> ensureOriginFetchesAllBranches(String workingDir) async {
    final refspecs = await _fetchRefspecs(workingDir);
    if (refspecs.isEmpty) return;
    var all = refspecs.any((refspec) => _same(refspec, _allBranches));
    if (!all && !await isShallow(workingDir)) {
      // Git refuses every fetch once two sources have the same target. That can
      // only happen when one is stored under another name than its own. Pull
      // requests are usually kept as origin/pr/<number>, which no branch is called.
      final renames = refspecs.any((refspec) =>
          refspec.target.startsWith(_onOrigin) &&
          !refspec.source.startsWith('refs/pull/') &&
          refspec.source !=
              'refs/heads/${refspec.target.substring(_onOrigin.length)}');
      all = !renames && await _addRefspec(workingDir, _allBranches);
    }
    for (final refspec in refspecs) {
      if (!refspec.target.startsWith(_onOrigin)) continue;
      final branch = refspec.target.substring(_onOrigin.length);
      if (branch.contains('*') || refspec.source != 'refs/heads/$branch') {
        continue;
      }
      final only = _onlyBranch(branch);
      if (all ||
          refspecs.any((other) => _same(other, only)) ||
          await _addRefspec(workingDir, only)) {
        await _removeRefspec(workingDir, refspec);
      }
    }
  }

  static Future<bool> _addRefspec(String workingDir, _Refspec refspec) async {
    final result = await runGit(
      ['config', '--add', _fetchKey, refspec.raw],
      workingDir: workingDir,
      shell: false,
    );
    return result.exitCode == 0;
  }

  static Future<void> _removeRefspec(String workingDir, _Refspec refspec) async {
    final escaped = refspec.raw.replaceAllMapped(
        RegExp(r'[.\[\]{}()*+?^$|\\]'), (match) => '\\${match[0]}');
    await runGit(
      ['config', '--unset-all', _fetchKey, '^$escaped\$'],
      workingDir: workingDir,
      shell: false,
    );
  }

  /// Call after [branch] was pushed to origin. A shallow or single-branch clone
  /// only knows the branch it was made from: git would go on as if this one was
  /// not on origin.
  static Future<void> rememberPublished(
    String workingDir,
    String branch,
  ) async {
    final source = 'refs/heads/$branch';
    final target = '$_onOrigin$branch';
    final only = _onlyBranch(branch);
    final stored = (await _fetchRefspecs(workingDir)).any((refspec) {
      if (refspec.target.isEmpty) return false;
      if (refspec.target == target || _same(refspec, only)) return true;
      // Another branch as [_onlyBranch].
      if (refspec.source.startsWith('refs/h*eads/')) return false;
      final [start, ...end] = refspec.source.split('*');
      return end.isEmpty
          ? start == source
          : source.length >= start.length + end.single.length &&
              source.startsWith(start) &&
              source.endsWith(end.single);
    });
    if (stored) return;
    await _addRefspec(workingDir, only);
    // Not from the local branch: it may have got a commit during the push.
    await runGit(
      ['fetch', '--quiet', '--refmap=', 'origin', '+$source:$target'],
      workingDir: workingDir,
      shell: false,
    );
  }

  /// Fetch and prune the branches of origin. Returns why it failed: what is known
  /// about origin is then old. A repo without origin has nothing to fetch.
  ///
  /// Only touches `refs/remotes/`: with a refspec into `refs/heads/`, as in a
  /// mirror, a plain `git fetch --prune` deletes the branches origin lacks.
  static Future<String?> fetchAllBranches(String workingDir) async {
    final origin = await runGit(
      ['config', '--get', 'remote.origin.url'],
      workingDir: workingDir,
    );
    if (origin.exitCode == 1) return null;
    await ensureOriginFetchesAllBranches(workingDir);
    final refspecs = [
      for (final refspec in await _fetchRefspecs(workingDir))
        if (refspec.source.startsWith('^') ||
            refspec.target.startsWith('refs/remotes/'))
          refspec,
    ];
    if (refspecs.every((refspec) => refspec.source.startsWith('^'))) return null;
    final result = await runGit(
      [
        'fetch',
        '--prune',
        '--quiet',
        // Or git also stores them where the configured refspecs say.
        '--refmap=',
        'origin',
        for (final refspec in refspecs) refspec.raw,
      ],
      workingDir: workingDir,
      shell: false,
    );
    return result.exitCode == 0 ? null : _failure(result);
  }

  static String _failure(ProcessResult result) {
    final reason = (result.stderr as String).trim();
    return reason.isEmpty ? 'git exit code ${result.exitCode}' : reason;
  }

  /// Single source of truth for the local-only part of git status.
  ///
  /// Counting changed files used to be written out three times with three
  /// slightly different line-splitting expressions; only two of them were under
  /// test. Route every caller through here instead of running the commands again.
  ///
  /// Returns an empty branch name if HEAD cannot be resolved (empty repo), and
  /// `0` changed files if `status` fails — never a leftover from an earlier read.
  ///
  /// Do NOT reuse this branch name to gate a WRITE. It is for display and for
  /// comparing against remote refs, and the probe it uses reports two states
  /// ambiguously: an unborn HEAD comes back `''`, and a detached HEAD comes back
  /// as the literal `'HEAD'`, which reads like an ordinary branch name. To ask
  /// "is HEAD actually sitting on branch X" use [headBranch] or [requireHead];
  /// the comment in [publishBranch] has the measured exit codes and what went
  /// wrong when a weaker probe gated the empty commit.
  static Future<LocalGitStatus> loadLocalStatus(String workingDir) async {
    final branchResult = await runGit(
      ['rev-parse', '--abbrev-ref', 'HEAD'],
      workingDir: workingDir,
    );
    var branch = branchResult.exitCode == 0
        ? (branchResult.stdout as String).trim()
        : '';
    // Git's answer for `x` when a tag is called `x` too.
    if (branch.startsWith('heads/')) {
      branch = await headBranch(workingDir) ?? branch;
    }

    final statusResult = await runGit(
      ['status', '--porcelain'],
      workingDir: workingDir,
    );
    // LineSplitter handles both \n and Windows \r\n.
    final changedFiles = statusResult.exitCode == 0
        ? LineSplitter.split((statusResult.stdout as String).trimRight())
              .where((l) => l.isNotEmpty)
              .length
        : 0;

    return (branch: branch, changedFiles: changedFiles);
  }

  /// Refresh the remote-tracking ref, then measure divergence against it.
  ///
  /// These two steps are one unit on purpose. Measuring `behind` without
  /// fetching first reads a stale remote-tracking ref and silently reports `0`;
  /// that bug shipped once already. Keeping the fetch and the re-measure inside
  /// one call makes it impossible to drop the second half by accident.
  static Future<FetchedDivergence> fetchThenDiverge(String workingDir) async {
    final fetchResult = await runGit(
      ['fetch', '--quiet'],
      workingDir: workingDir,
    );
    final divergence = await loadUpstreamDivergence(workingDir);
    return (
      fetchFailed: fetchResult.exitCode != 0,
      divergence: divergence,
    );
  }

  /// Count commits on HEAD that exist on no remote at all.
  ///
  /// Needed when the branch has no upstream: [loadUpstreamDivergence] reports
  /// `ahead: 0` there (correctly — there is nothing to be ahead *of*), which
  /// would otherwise hide a brand-new branch full of unpublished work. Such a
  /// branch needs Publish, not Push.
  ///
  /// Unlike `@{upstream}` this never fails on a valid repo: `--not --remotes`
  /// resolves to "no remotes" rather than a fatal error.
  static Future<int> loadUnpublishedCount(String workingDir) async {
    final result = await runGit(
      ['rev-list', '--count', 'HEAD', '--not', '--remotes'],
      workingDir: workingDir,
    );
    if (result.exitCode != 0) return 0;
    return int.tryParse((result.stdout as String).trim()) ?? 0;
  }

  /// Local half of the "is Publish a real option here?" gate — the rules that
  /// need no git call. Callers combine it with the remote check, which costs a
  /// `Process.run`, so the `&&` order matters: keep this first.
  ///
  /// A count is only worth showing when the action it invites can actually
  /// succeed; a badge offering an impossible Publish is worse than no badge.
  /// Publish is impossible when:
  ///   - the branch already has an upstream → Push, not Publish;
  ///   - there is no branch name (`git init` with no commit yet) → nothing to
  ///     publish, and `HEAD --not --remotes` would count the whole history;
  ///   - HEAD is detached → `push -u origin HEAD` is rejected as not a full
  ///     refname.
  ///
  /// Extracted as a pure predicate on purpose: inside `loadBranchStatus` the
  /// empty-branch rule was **unobservable** (an unborn branch also makes the
  /// count command exit 128, so the count was 0 whether the rule ran or not),
  /// which meant it could be deleted with every test still green. Here each
  /// rule has an input that distinguishes it.
  static bool canPublishBranch({
    required bool hasUpstream,
    required String branch,
  }) {
    return !hasUpstream && branch.isNotEmpty && branch != 'HEAD';
  }

  /// The whole "unpublished commits worth offering a Publish for" measurement:
  /// gate first, count only if the gate passes. Returns 0 whenever Publish
  /// cannot succeed, so callers can drive both the badge and the button off this
  /// single number instead of re-deriving the gate per screen.
  ///
  /// Every surface showing that badge/button MUST come through here. The gate
  /// used to be written out at the call site, and the second screen to want the
  /// same number copied a *different* subset of the rules — the same drift that
  /// produced four bugs in the ahead/behind counts.
  ///
  /// [getRemoteUrl] costs a `Process.run`, so it stays behind the cheap local
  /// rules — do not hoist it into [canPublishBranch]'s parameters.
  static Future<int> loadPublishableCount(
    String workingDir, {
    required bool hasUpstream,
    required String branch,
  }) async {
    if (!canPublishBranch(hasUpstream: hasUpstream, branch: branch)) return 0;
    // No remote at all: `HEAD --not --remotes` would count the entire history,
    // and publishing fails with "'origin' does not appear to be a git repository".
    if (await getRemoteUrl(workingDir) == null) return 0;
    return loadUnpublishedCount(workingDir);
  }

  /// Single source of truth for ahead/behind counts vs the upstream.
  ///
  /// Every git-status code path MUST go through this instead of running
  /// `rev-list` itself. Three separate implementations used to exist and drifted
  /// apart three times: one gained an `ahead` count the others lacked, and two
  /// of them left the previous read's number in place when `rev-list` failed, so
  /// a stale badge survived a branch switch.
  ///
  /// Callers MUST assign all three returned fields unconditionally — never skip
  /// the assignment on `hasUpstream == false`, or the leftover-value bug returns.
  ///
  /// This applies to a value that was actually returned. If the call itself
  /// throws (git missing from PATH, working dir gone), a caller may deliberately
  /// keep its previous snapshot instead: `other_projects_provider` does that, and
  /// it is correct there because *every* field stays stale together — including
  /// the branch name — so no branch/count mismatch can appear on screen. Do not
  /// "fix" that catch into writing zeros for this field alone.
  static Future<UpstreamDivergence> loadUpstreamDivergence(
    String workingDir,
  ) async {
    final aheadResult = await runGit(
      ['rev-list', '--count', '@{upstream}..HEAD'],
      workingDir: workingDir,
    );
    // Both counts resolve `@{upstream}`, so they fail together. Bailing out here
    // guarantees the pair can never be half-updated.
    if (aheadResult.exitCode != 0) {
      return (ahead: 0, behind: 0, hasUpstream: false);
    }
    final ahead = int.tryParse((aheadResult.stdout as String).trim()) ?? 0;

    final behindResult = await runGit(
      ['rev-list', '--count', 'HEAD..@{upstream}'],
      workingDir: workingDir,
    );
    final behind = behindResult.exitCode == 0
        ? (int.tryParse((behindResult.stdout as String).trim()) ?? 0)
        : 0;

    return (ahead: ahead, behind: behind, hasUpstream: true);
  }

  /// Load local/remote branches, current branch status (changed files,
  /// behind/ahead count vs upstream).
  static Future<BranchesResult> loadBranches(String workingDir) async {
    // Get branch list
    final result = await runGit(
      ['branch', '-a', '--format=%(refname)'],
      workingDir: workingDir,
    );
    if (result.exitCode != 0) {
      return (
        local: <String>[],
        remote: <String>[],
        current: '',
        changedFiles: 0,
        behindRemote: 0,
        aheadRemote: 0,
        hasUpstream: false,
        onlyClonedBranch: false,
      );
    }

    final localBranches = <String>{};
    final remoteBranches = <String>{};
    for (final ref
        in (result.stdout as String)
            .split('\n')
            .map((b) => b.trim())
            .where((b) => b.isNotEmpty)) {
      if (ref == 'refs/remotes/origin/HEAD') continue;
      if (ref.startsWith('refs/heads/')) {
        localBranches.add(ref.substring('refs/heads/'.length));
      } else if (ref.startsWith('refs/remotes/origin/')) {
        remoteBranches.add(ref.substring('refs/remotes/origin/'.length));
      }
    }

    // Current branch + changed files via the shared local-status helper.
    final local = await loadLocalStatus(workingDir);
    final current = local.branch;
    final changed = local.changedFiles;

    final divergence = await loadUpstreamDivergence(workingDir);

    return (
      local: localBranches.toList(),
      remote: remoteBranches.toList(),
      current: current,
      changedFiles: changed,
      behindRemote: divergence.behind,
      aheadRemote: divergence.ahead,
      hasUpstream: divergence.hasUpstream,
      onlyClonedBranch: await isShallow(workingDir) &&
          !(await _fetchRefspecs(workingDir))
              .any((refspec) => _same(refspec, _allBranches)),
    );
  }

  /// Push the current branch to its already-configured upstream.
  ///
  /// Only valid when the branch has an upstream (see [BranchesResult.hasUpstream]);
  /// for a brand-new local branch use [publishBranch] instead. Works on whatever
  /// HEAD is on, so call [requireHead] first.
  static Future<GitResult> pushCurrentBranch(String workingDir) async {
    final result = await runGit(['push'], workingDir: workingDir);
    // git push writes progress + rejection reasons to stderr, so surface both
    // streams instead of swallowing the failure detail.
    final stdoutText = (result.stdout as String).trim();
    final stderrText = (result.stderr as String).trim();
    final output = [
      stdoutText,
      stderrText,
    ].where((s) => s.isNotEmpty).join('\n');
    if (result.exitCode == 0) {
      return (
        success: true,
        output: output.isEmpty ? 'Pushed to origin' : output,
      );
    }
    return (
      success: false,
      output: output.isEmpty ? 'Push failed' : 'Push failed: $output',
    );
  }

  /// Switch to an existing branch. One that is only on origin gets a local
  /// branch that follows it.
  static Future<GitResult> switchBranch(
    String workingDir,
    String branch,
  ) async {
    // Not left to `git checkout`: it would take a tag of that name.
    final onOrigin = 'refs/remotes/origin/$branch';
    if (!await _refExists(workingDir, 'refs/heads/$branch') &&
        await _refExists(workingDir, onOrigin)) {
      return createBranch(workingDir, branch, baseBranch: onOrigin);
    }
    final result = await _checkout(workingDir, branch);
    if (result.exitCode == 0) {
      return (success: true, output: 'Switched to $branch');
    }
    return (success: false, output: (result.stderr as String).trim());
  }

  /// `--`: a file or folder may have the name of the branch.
  static Future<ProcessResult> _checkout(String workingDir, String branch) =>
      runGit(['checkout', branch, '--'], workingDir: workingDir, shell: false);

  /// Switch to [branch]. When it exists neither here nor on any remote, create it
  /// from HEAD.
  static Future<GitResult> switchOrCreateBranch(
    String workingDir,
    String branch,
  ) async {
    final switched = await switchBranch(workingDir, branch);
    if (switched.success) return switched;
    final known = await runGit(
      ['for-each-ref', 'refs/heads/$branch', 'refs/remotes/*/$branch'],
      workingDir: workingDir,
      shell: false,
    );
    final missing =
        known.exitCode == 0 && (known.stdout as String).trim().isEmpty;
    return missing ? createBranch(workingDir, branch) : switched;
  }

  static Future<bool> _refExists(String workingDir, String ref) async {
    final result = await runGit(
      ['show-ref', '--verify', '--quiet', ref],
      workingDir: workingDir,
      shell: false,
    );
    return result.exitCode == 0;
  }

  /// Bring [branch], which is not checked out, up to date with its upstream, or
  /// with the same name on origin. Returns git's exit code.
  ///
  /// Only as a fast-forward, and without touching the working tree or the stash.
  /// Git itself refuses when the branch has diverged or is checked out.
  static Future<int> fastForwardBranch(
    String workingDir,
    String branch, {
    required void Function(String line) onOutput,
  }) async {
    // Not `%(upstream)`: that is empty for a remote given as a URL.
    Future<String> config(String key) async {
      final result = await runGit(
        ['config', '--get', 'branch.$branch.$key'],
        workingDir: workingDir,
        shell: false,
      );
      return (result.stdout as String).trim();
    }

    var remote = await config('remote');
    var ref = await config('merge');
    if (remote.isEmpty || ref.isEmpty) {
      remote = 'origin';
      ref = 'refs/heads/$branch';
    }
    final output = <String>[];
    final exitCode = await runGitWithInput(
      // A user's `fetch.prune` must not apply to the local branch.
      ['fetch', '--no-prune', remote, '$ref:refs/heads/$branch'],
      root: workingDir,
      onOutput: output.add,
    );
    if (exitCode == 1) {
      // Also refused when there are only new local commits: nothing to pull.
      final upToDate = await runGit(
        ['merge-base', '--is-ancestor', 'FETCH_HEAD', 'refs/heads/$branch'],
        workingDir: workingDir,
        shell: false,
      );
      if (upToDate.exitCode == 0) return 0;
    }
    output.forEach(onOutput);
    return exitCode;
  }

  /// Create a new branch and switch to it.
  /// If [baseBranch] is provided, creates from that branch instead of HEAD. Pass
  /// a full ref (`refs/heads/x`): a plain name may also be a tag.
  ///
  /// The new branch only follows a remote branch of its own name; otherwise a
  /// push of the new branch would be meant for the branch it was made from.
  static Future<GitResult> createBranch(
    String workingDir,
    String name, {
    String? baseBranch,
  }) async {
    final result = await runGit(
      [
        'checkout',
        if (baseBranch != 'refs/remotes/origin/$name') '--no-track',
        '-b',
        name,
        if (baseBranch != null) baseBranch,
      ],
      workingDir: workingDir,
      shell: false,
    );
    if (result.exitCode == 0) {
      return (success: true, output: 'Created and switched to $name');
    }
    return (success: false, output: (result.stderr as String).trim());
  }

  static Future<String?> _sha(String workingDir, String ref) async {
    final result = await runGit(
      ['rev-parse', '-q', '--verify', '$ref^{commit}'],
      workingDir: workingDir,
      shell: false,
    );
    return result.exitCode == 0 ? (result.stdout as String).trim() : null;
  }

  /// Look at what is lost when [branch] is deleted here AND on origin. Git does
  /// not say it: `git branch -d` is content when the commits are on origin.
  static Future<DeleteCheck> checkDelete(
    String workingDir,
    String branch,
  ) async {
    final onOrigin = 'refs/remotes/origin/$branch';
    // Another branch of origin only counts as a copy while it still is there.
    final fetchError = await fetchAllBranches(workingDir);
    // With both sides: a plain `fetch origin <branch>` does not update
    // origin/<branch> in a shallow or single-branch clone.
    final fetch = await runGit(
      [
        'fetch',
        '--quiet',
        '--refmap=',
        'origin',
        '+refs/heads/$branch:$onOrigin',
      ],
      workingDir: workingDir,
      shell: false,
    );
    final localSha = await _sha(workingDir, 'refs/heads/$branch');
    final remoteSha = await _sha(workingDir, onOrigin);
    DeleteCheck unknown(String error) => (
          onlyCopies: 0,
          error: error,
          localSha: localSha,
          remoteSha: remoteSha,
        );
    if (fetchError != null) return unknown(fetchError);
    if (fetch.exitCode != 0) return unknown(_failure(fetch));
    if (localSha == null || remoteSha == null) {
      return unknown('$branch cannot be read');
    }

    final count = await runGit(
      [
        'rev-list',
        '--count',
        localSha,
        remoteSha,
        '--not',
        '--exclude=$branch',
        '--branches',
        // origin/HEAD is only another name for one of the branches of origin.
        '--exclude=origin/$branch',
        '--exclude=origin/HEAD',
        // Where [_onlyBranch] may store a branch a second time.
        '--exclude=eads/*',
        '--remotes',
        '--tags',
      ],
      workingDir: workingDir,
      shell: false,
    );
    final onlyCopies = count.exitCode == 0
        ? int.tryParse((count.stdout as String).trim())
        : null;
    if (onlyCopies == null) return unknown(_failure(count));
    return (
      onlyCopies: onlyCopies,
      error: null,
      localSha: localSha,
      remoteSha: remoteSha,
    );
  }

  /// Delete a local branch. Use [force] for `-D` (force delete unmerged). With
  /// [expected], only while the branch is still on that commit.
  static Future<GitResult> deleteBranch(
    String workingDir,
    String name, {
    bool force = false,
    String? expected,
  }) async {
    if (expected != null &&
        await _sha(workingDir, 'refs/heads/$name') != expected) {
      return (success: false, output: '$name has changed since it was checked');
    }
    final result = await runGit(
      ['branch', force ? '-D' : '-d', name],
      workingDir: workingDir,
      shell: false,
    );
    if (result.exitCode == 0) {
      final prefix = force ? 'Force deleted' : 'Deleted';
      return (success: true, output: '$prefix branch $name');
    }
    return (success: false, output: _failure(result));
  }

  /// Delete a branch on origin, only while it is still on the commit [expected]
  /// there: somebody may have pushed since.
  static Future<GitResult> deleteRemoteBranch(
    String workingDir,
    String name, {
    required String? expected,
  }) async {
    if (expected == null) {
      return (success: false, output: 'the commit of $name there is unknown');
    }
    // The full ref, because git refuses a plain name that is also a tag there.
    final ref = 'refs/heads/$name';
    final result = await runGit(
      [
        'push',
        '--force-with-lease=$ref:$expected',
        'origin',
        ':$ref',
      ],
      workingDir: workingDir,
      shell: false,
    );
    if (result.exitCode == 0) {
      return (success: true, output: 'Deleted remote branch $name');
    }
    return (success: false, output: _failure(result));
  }

  /// Whether [branch] is the head of an open PR on GitHub, null when that cannot
  /// be found out (gh missing, offline, not logged in, not a GitHub repo).
  static Future<bool?> hasOpenPR(String workingDir, String branch) async {
    // Only pass GH_TOKEN as fallback when gh is not natively authenticated
    Map<String, String>? env;
    final token = await StorageService.getDefaultGitToken();
    if (token != null) {
      final authCheck = await PlatformService.runGh(['auth', 'status']);
      if (authCheck.exitCode != 0) {
        env = {'GH_TOKEN': token};
      }
    }
    final result = await PlatformService.runGh(
      [
        'pr',
        'list',
        '--head',
        branch,
        '--state',
        'open',
        '--json',
        'number',
        '--limit',
        '1',
      ],
      workingDirectory: workingDir,
      environment: env,
    );
    if (result.exitCode != 0) return null;
    // gh returns "[]" when no PRs found
    try {
      final found = jsonDecode(result.stdout as String);
      return found is List ? found.isNotEmpty : null;
    } on FormatException {
      return null;
    }
  }

  /// Check if a delete failure is due to unmerged branch.
  static bool isNotFullyMergedError(String errorOutput) {
    return errorOutput.contains('not fully merged');
  }

  /// Pushes [branch] to origin and makes it follow the branch there. The full
  /// ref, because git refuses a plain name that is also a tag; both sides of it,
  /// or `push.default=upstream` could send it to the branch it follows now. Run
  /// it without a shell.
  static List<String> publishArgs(String branch) =>
      ['push', '-u', 'origin', 'refs/heads/$branch:refs/heads/$branch'];

  /// Publish a local branch to origin.
  ///
  /// Creates an empty commit so the branch has its own commit on GitHub — but
  /// ONLY when [branch] is the branch currently checked out. `git commit` always
  /// writes to HEAD, so doing it for any other branch put the commit on the
  /// branch the user was standing on (dirtying e.g. `main`) while [branch] went
  /// up to origin without a commit of its own — the exact opposite of the point.
  /// The dialog reaches this method from its `!isCurrent` arm, so that case is
  /// real, not theoretical. For a non-current branch we just push the ref, which
  /// is what `SimpleGitPushDialog` does.
  static Future<GitResult> publishBranch(
    String workingDir,
    String branch,
  ) async {
    // `symbolic-ref HEAD` ([headBranch]) — deliberately none of the obvious
    // alternatives, and deliberately NO fail-open into the commit.
    //
    // Measured rc, git 2.53: normal branch rc=0 + name · **unborn HEAD rc=0 +
    // name** · detached rc=128 · not a repo rc=128. That unborn case is why:
    // `rev-parse --abbrev-ref HEAD` exits 128 there, and `branch
    // --show-current` does not exist before git 2.22 (Debian 10 ships 2.20) and
    // exits 129 — so both need "rc != 0 ⇒ commit anyway" to keep working, and
    // that clause is what put the empty commit back on whatever branch the user
    // happened to be standing on. Here rc != 0 means "HEAD is not on a branch,
    // or there is no repo", and in neither case may we commit: we just push the
    // ref, which is what `SimpleGitPushDialog` and `GitActionDialog` do anyway.
    //
    // Cost, accepted: outside a repo the caller now sees 'Push failed: fatal:
    // not a git repository' instead of 'Commit failed: …' — one notch less
    // specific, in exchange for no code path that writes a commit because a
    // *read* failed.
    if (await headBranch(workingDir) == branch) {
      // `commit --allow-empty` takes whatever is in the index and whatever
      // in-progress operation the repo is in the middle of, so "empty" holds for
      // neither. Two separate probes, because these are two separate states and
      // one does NOT imply the other: a resolved-as-ours merge conflict leaves
      // MERGE_HEAD set with an index that matches HEAD, so `diff --cached` says
      // "clean" while the commit would still finish the merge (measured: HEAD
      // becomes a 2-parent commit and `git merge --abort` then reports "There is
      // no merge to abort"). Reachable from this very dialog: mergeIntoCurrent
      // and mergeIntoTarget deliberately leave a conflict in place for the user
      // to resolve.
      // One ref per call on purpose: `rev-parse -q --verify A B C` is NOT "any of
      // these" — it exits 1 with empty output as soon as one ref is missing, so
      // the combined form would silently never fire and this guard would pass
      // everything (measured).
      //
      // A stopped rebase does not get here, it detaches HEAD. A stopped `git am`
      // leaves HEAD on the branch and has no ref of its own; `am --abort` would
      // drop the publish commit again.
      GitResult refuse(String reason) =>
          (success: false, output: 'Refusing to publish: $reason');
      GitResult refuseUnfinished(String what) => refuse(
          'this repo is in the middle of $what, and publishing would commit it '
          'as "publish new branch: $branch". Finish it (git commit) or abort it '
          'first.');
      if (await GitPullRebaseService.isRebaseInProgress(workingDir)) {
        return refuse('this repo is in the middle of a git am or a rebase. '
            'Finish it or abort it first.');
      }
      const inProgressRefs = {
        'MERGE_HEAD': 'a merge',
        'CHERRY_PICK_HEAD': 'a cherry-pick',
        'REVERT_HEAD': 'a revert',
      };
      for (final entry in inProgressRefs.entries) {
        final probe = await runGit(
          ['rev-parse', '-q', '--verify', entry.key],
          workingDir: workingDir,
        );
        if (probe.exitCode == 0) return refuseUnfinished(entry.value);
        // 1 = there is no such ref; anything else means we do not know.
        if (probe.exitCode != 1) {
          return refuse((probe.stderr as String).trim());
        }
      }

      final staged = await runGit(
        ['diff', '--cached', '--quiet'],
        workingDir: workingDir,
      );
      // 1 = differences found; any other non-zero is git itself failing.
      if (staged.exitCode == 1) {
        return refuse('there are staged changes that would be committed as '
            '"publish new branch: $branch". Commit or unstage them first.');
      }
      if (staged.exitCode != 0) {
        return refuse((staged.stderr as String).trim());
      }

      final commit = await runGit(
        ['commit', '--allow-empty', '-m', 'publish new branch: $branch'],
        workingDir: workingDir,
        shell: false,
      );
      if (commit.exitCode != 0) {
        return (
          success: false,
          output: 'Commit failed: ${(commit.stderr as String).trim()}',
        );
      }
    }

    final result = await runGit(
      publishArgs(branch),
      workingDir: workingDir,
      shell: false,
    );
    if (result.exitCode == 0) {
      await rememberPublished(workingDir, branch);
      return (success: true, output: 'Published $branch to origin');
    }
    return (
      success: false,
      output: 'Push failed: ${(result.stderr as String).trim()}',
    );
  }

  /// Fetch --prune and find local branches whose upstream is gone, except the one
  /// that is checked out.
  static Future<StaleBranchesResult> findStaleBranches(
    String workingDir,
  ) async {
    final fetchError = await fetchAllBranches(workingDir);
    if (fetchError != null) return (branches: <StaleBranch>[], error: fetchError);

    final result = await runGit(
      [
        'for-each-ref',
        '--format=%(HEAD) %(objectname) %(upstream:track) %(refname)',
        'refs/heads',
      ],
      workingDir: workingDir,
      shell: false,
    );
    if (result.exitCode != 0) {
      return (branches: <StaleBranch>[], error: _failure(result));
    }

    final gone = RegExp(r'^  ?([0-9a-f]+) \[gone\] refs/heads/(.+)$');
    final branches = <StaleBranch>[];
    for (final line in LineSplitter.split(result.stdout as String)) {
      final match = gone.firstMatch(line);
      if (match == null) continue;
      final sha = match[1]!;
      final count = await runGit(
        ['rev-list', '--count', sha, '--not', '--remotes'],
        workingDir: workingDir,
      );
      branches.add((
        name: match[2]!,
        sha: sha,
        unpushed: count.exitCode == 0
            ? int.tryParse((count.stdout as String).trim())
            : null,
      ));
    }
    return (branches: branches, error: null);
  }

  /// Delete stale branches (force), each only while it is still on the commit that
  /// was shown. [failed] holds the name and the reason.
  static Future<({List<String> deleted, List<String> failed})> deleteBranches(
    String workingDir,
    List<StaleBranch> branches,
  ) async {
    final deleted = <String>[];
    final failed = <String>[];
    for (final branch in branches) {
      final result = await deleteBranch(
        workingDir,
        branch.name,
        force: true,
        expected: branch.sha,
      );
      if (result.success) {
        deleted.add(branch.name);
      } else {
        failed.add('${branch.name} (${result.output})');
      }
    }
    return (deleted: deleted, failed: failed);
  }

  /// Merge the local branch [source] into HEAD, which is on [target].
  ///
  /// The full ref, because git prefers a tag of the same name. Its default
  /// message would then name the ref, so write the usual one.
  static Future<ProcessResult> _merge(
    String workingDir,
    String source,
    String target,
  ) {
    final into =
        target == 'main' || target == 'master' ? '' : ' into $target';
    return runGit(
      ['merge', '-m', "Merge branch '$source'$into", 'refs/heads/$source'],
      workingDir: workingDir,
      shell: false,
    );
  }

  /// Merge a branch into the current branch, then push. Throws a [HeadProblem]
  /// when HEAD is not on [currentBranch] or something is unfinished.
  static Future<MergeResult> mergeIntoCurrent(
    String workingDir,
    String sourceBranch,
    String currentBranch,
  ) async {
    await requireHead(workingDir, currentBranch, idle: true);
    final result = await _merge(workingDir, sourceBranch, currentBranch);
    if (result.exitCode != 0) {
      final stderr = (result.stderr as String).trim();
      final stdout = (result.stdout as String).trim();
      return (
        success: false,
        output: stderr.isNotEmpty ? stderr : stdout,
        currentBranch: currentBranch,
      );
    }

    // Push after merge
    final push = await runGit(['push'], workingDir: workingDir);
    if (push.exitCode == 0) {
      return (
        success: true,
        output: 'Merged $sourceBranch into $currentBranch and pushed',
        currentBranch: currentBranch,
      );
    }
    return (
      success: false,
      output:
          'Merged $sourceBranch into $currentBranch (push failed: ${(push.stderr as String).trim()})',
      currentBranch: currentBranch,
    );
  }

  /// Merge current branch into a target branch:
  /// checkout target → merge current → push → checkout back. Throws a
  /// [HeadProblem] like [mergeIntoCurrent].
  static Future<MergeResult> mergeIntoTarget(
    String workingDir,
    String currentBranch,
    String targetBranch,
  ) async {
    await requireHead(workingDir, currentBranch, idle: true);

    // Checkout target
    var result = await _checkout(workingDir, targetBranch);
    if (result.exitCode != 0) {
      return (
        success: false,
        output:
            'Checkout $targetBranch failed: ${(result.stderr as String).trim()}',
        currentBranch: currentBranch,
      );
    }

    // Merge current into target
    result = await _merge(workingDir, currentBranch, targetBranch);
    final String output;
    var pushed = false;
    if (result.exitCode != 0) {
      final stderr = (result.stderr as String).trim();
      final stdout = (result.stdout as String).trim();
      final reason = stderr.isNotEmpty ? stderr : stdout;
      // A conflict: stay on target so the user can resolve it. Otherwise git did
      // not start the merge (staged files) and there is nothing to stay for.
      if (await GitPullRebaseService.isBusy(workingDir)) {
        return (
          success: false,
          output: 'Merge failed, now on $targetBranch: $reason',
          currentBranch: targetBranch,
        );
      }
      output = 'Merge failed: $reason';
    } else {
      // Push target
      final push = await runGit(['push'], workingDir: workingDir);
      pushed = push.exitCode == 0;
      final merged = 'Merged $currentBranch into $targetBranch';
      output = pushed
          ? '$merged and pushed'
          : '$merged (push failed: ${(push.stderr as String).trim()})';
    }

    // Checkout back to original branch
    final back = await _checkout(workingDir, currentBranch);
    if (back.exitCode != 0) {
      return (
        success: false,
        output: '$output\nStill on $targetBranch, checkout $currentBranch '
            'failed: ${(back.stderr as String).trim()}',
        currentBranch: targetBranch,
      );
    }
    return (success: pushed, output: output, currentBranch: currentBranch);
  }

  /// Get the HTTPS URL for the remote origin of a git repository.
  /// Returns `null` if no remote is configured or parsing fails.
  static Future<String?> getRemoteUrl(String workingDir) async {
    final result = await runGit(
      ['remote', 'get-url', 'origin'],
      workingDir: workingDir,
    );
    if (result.exitCode != 0) return null;
    var url = (result.stdout as String).trim();
    if (url.isEmpty) return null;
    // Convert SSH to HTTPS: git@github.com:org/repo.git → https://github.com/org/repo
    if (url.startsWith('git@')) {
      url = url.replaceFirstMapped(
        RegExp(r'git@([^:]+):(.+)'),
        (m) => 'https://${m[1]}/${m[2]}',
      );
    }
    url = withoutUserInfo(url);
    // Remove trailing .git
    if (url.endsWith('.git')) {
      url = url.substring(0, url.length - 4);
    }
    return url;
  }

  /// Open a URL in the default browser (cross-platform). Throws when that
  /// failed.
  static Future<void> openInBrowser(String url) async {
    final cmd = Platform.isMacOS
        ? 'open'
        : Platform.isWindows
        ? 'start'
        : 'xdg-open';
    final result = await Process.run(cmd, [url], runInShell: true);
    if (result.exitCode != 0) {
      throw ProcessException(
          cmd, [url], result.stderr.toString().trim(), result.exitCode);
    }
  }
}
