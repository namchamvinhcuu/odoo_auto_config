import 'package:flutter/material.dart';

import 'package:odoo_auto_config/constants/app_constants.dart';
import 'package:odoo_auto_config/l10n/l10n_extension.dart';
import 'package:odoo_auto_config/services/git_branch_service.dart';
import 'package:odoo_auto_config/widgets/create_branch_dialog.dart';
import 'package:odoo_auto_config/widgets/git_error_text.dart';

/// Callback to build a sub-dialog widget.
/// [name] is the display name, [path] is the working directory.
typedef GitDialogBuilder = Widget Function(String name, String path);

/// Callback to build a pull dialog. [targetBranch] is another branch than the
/// one checked out.
typedef GitPullDialogBuilder =
    Widget Function(String name, String path, {String? targetBranch});

/// Callback to build a PR dialog with current branch info.
typedef GitPRDialogBuilder =
    Widget Function(String name, String path, String currentBranch);

/// Callback to build a prune dialog that returns branches to delete.
typedef GitPruneDialogBuilder = Widget Function(List<StaleBranch> branches);

/// Unified Git Branches dialog used by both Other Projects and Odoo Workspace.
///
/// All git logic is shared; sub-dialogs (pull, commit, PR, prune) are injected
/// via builder callbacks so each context can use its own dialog implementation.
class GitBranchDialog extends StatefulWidget {
  final String path;
  final String displayName;
  final String currentBranch;
  final Color Function(String) branchColor;
  final void Function(String branch) onChanged;

  // Sub-dialog builders
  final GitPullDialogBuilder pullDialogBuilder;
  final GitDialogBuilder commitDialogBuilder;
  final GitPRDialogBuilder prDialogBuilder;
  final GitPruneDialogBuilder pruneDialogBuilder;

  const GitBranchDialog({
    super.key,
    required this.path,
    required this.displayName,
    required this.currentBranch,
    required this.branchColor,
    required this.onChanged,
    required this.pullDialogBuilder,
    required this.commitDialogBuilder,
    required this.prDialogBuilder,
    required this.pruneDialogBuilder,
  });

  @override
  State<GitBranchDialog> createState() => _GitBranchDialogState();
}

class _GitBranchDialogState extends State<GitBranchDialog> {
  List<String> _local = [];
  List<String> _remote = [];
  String _current = '';
  bool _loading = true;
  bool _switching = false;
  String? _message;
  bool _isError = false;
  int _changedFiles = 0;
  int _behindRemote = 0;
  int _aheadRemote = 0;
  bool _hasUpstream = false;
  bool _onlyClonedBranch = false;

  /// Why the last fetch failed: what is known about origin is then old.
  String? _fetchError;

  @override
  void initState() {
    super.initState();
    _current = widget.currentBranch;
    _loadBranches(fetch: true);
  }

  // Needs a catch more than the action handlers do: this one runs from
  // initState, so a repo that has been deleted or a volume that has been
  // unmounted throws ProcessException before the first frame — and with
  // _loading stuck true, setDialogRunning stuck true and PopScope holding ESC,
  // the dialog opens as a spinner that cannot be closed or explained. The catch
  // has to set _message too, or the user still gets no reason.
  Future<void> _loadBranches({bool fetch = false}) async {
    setState(() => _loading = true);
    if (mounted) context.setDialogRunning(true);
    try {
      final fetchError = fetch
          ? await GitBranchService.fetchAllBranches(widget.path)
          : null;
      final result = await GitBranchService.loadBranches(widget.path);
      if (!mounted) return;
      if (fetch) _fetchError = fetchError;
      // Empty when it could not be read: keep the name we have.
      final switched = result.current.isNotEmpty && result.current != _current;
      setState(() {
        if (switched) _current = result.current;
        _local = result.local
          ..sort((a, b) {
            if (a == _current) return -1;
            if (b == _current) return 1;
            return a.compareTo(b);
          });
        _remote = result.remote..sort();
        _changedFiles = result.changedFiles;
        _behindRemote = result.behindRemote;
        _aheadRemote = result.aheadRemote;
        _hasUpstream = result.hasUpstream;
        _onlyClonedBranch = result.onlyClonedBranch;
        _loading = false;
        if (fetchError != null) {
          _message = context.l10n.gitBranchFetchFailed(fetchError);
          _isError = true;
        }
      });
      context.setDialogRunning(false);
      if (switched) widget.onChanged(_current);
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _message = e.toString();
          _isError = true;
        });
        context.setDialogRunning(false);
      }
    }
  }

  Future<void> _checkout(String branch) async {
    setState(() {
      _switching = true;
      _message = null;
    });
    context.setDialogRunning(true);
    final result = await GitBranchService.switchBranch(widget.path, branch);
    if (!mounted) return;
    if (result.success) {
      setState(() {
        _current = branch;
        _switching = false;
        _message = result.output;
        _isError = false;
      });
      context.setDialogRunning(false);
      widget.onChanged(branch);
      _loadBranches();
    } else {
      setState(() {
        _switching = false;
        _message = result.output;
        _isError = true;
      });
      context.setDialogRunning(false);
    }
  }

  /// True when the branch has local commits that are not on the upstream yet
  /// and nothing is left to commit — the Commit button slot turns into Push.
  ///
  /// Without this, a clean tree with unpushed commits showed a *disabled*
  /// Commit button and no hint at all that a push was still needed.
  bool get _needsPush =>
      _hasUpstream && _aheadRemote > 0 && _changedFiles == 0;

  Future<void> _pushCurrentBranch() async {
    setState(() {
      _switching = true;
      _message = null;
    });
    context.setDialogRunning(true);
    try {
      await GitBranchService.requireHead(widget.path, _current);
      final result = await GitBranchService.pushCurrentBranch(widget.path);
      if (!mounted) return;
      setState(() {
        _switching = false;
        _message = result.output;
        _isError = !result.success;
      });
      context.setDialogRunning(false);
    } catch (e) {
      _showError(e);
    }
    // Refresh so the ahead count (and the Push button) clears after success.
    if (mounted) await _loadBranches();
  }

  /// A git action threw [error]: unlock the dialog and say why.
  void _showError(Object error) {
    if (!mounted) return;
    setState(() {
      _switching = false;
      _message = gitErrorText(context.l10n, error);
      _isError = true;
    });
    context.setDialogRunning(false);
  }

  Future<void> _createBranch() async {
    // A reload can change these while the dialog is open.
    final current = _current;
    final local = _local;
    final input = await AppDialog.show<NewBranch>(
      context: context,
      builder: (_) => CreateBranchDialog(
        // Without a branch (detached HEAD, no commit yet) it is in no list.
        bases: {
          if (current.isNotEmpty) current,
          ...local,
          ..._remote.map((r) => 'origin/$r'),
        }.toList(),
        initialBase: current.isEmpty ? null : current,
      ),
    );
    if (input == null || !mounted) return;

    try {
      String? base;
      if (input.base.isEmpty || input.base == current) {
        // From HEAD. On a branch it must still be the one that was shown;
        // `HEAD` is what a detached one shows.
        if (current.isNotEmpty && current != 'HEAD') {
          await GitBranchService.requireHead(widget.path, current);
        }
      } else {
        base = local.contains(input.base)
            ? 'refs/heads/${input.base}'
            : 'refs/remotes/${input.base}';
      }
      final result = await GitBranchService.createBranch(
        widget.path,
        input.name,
        baseBranch: base,
      );
      if (!mounted) return;
      setState(() {
        if (result.success) _current = input.name;
        _message = result.output;
        _isError = !result.success;
      });
      if (result.success) widget.onChanged(input.name);
    } catch (e) {
      _showError(e);
    }
    if (mounted) await _loadBranches();
  }

  Future<void> _deleteBranch(String branch) async {
    final hasRemote = _remote.contains(branch);
    var deleteRemote = false;

    final confirmed = await AppDialog.show<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Row(
            children: [
              Text(ctx.l10n.gitBranchDeleteTitle),
              const Spacer(),
              AppDialog.closeButton(ctx),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(ctx.l10n.gitBranchDeleteConfirm(branch)),
              if (hasRemote) ...[
                const SizedBox(height: AppSpacing.md),
                GestureDetector(
                  onTap: () =>
                      setDialogState(() => deleteRemote = !deleteRemote),
                  child: Row(
                    children: [
                      Checkbox(
                        value: deleteRemote,
                        onChanged: (v) =>
                            setDialogState(() => deleteRemote = v ?? false),
                      ),
                      Text(ctx.l10n.gitBranchDeleteRemote),
                    ],
                  ),
                ),
              ],
            ],
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: FilledButton.styleFrom(backgroundColor: Colors.red),
              child: Text(ctx.l10n.delete),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true || !mounted) return;

    if (deleteRemote) {
      await _deleteHereAndOnOrigin(branch);
      return;
    }

    // Git takes a branch of origin for a copy, also one that is gone by now.
    final fetchError = _fetchError;
    if (fetchError != null) {
      final doubt = context.l10n.gitBranchCopiesUnknown(branch, fetchError);
      if (!await _confirmForceDelete([doubt]) || !mounted) return;
    }

    var result = await _whileBusy(
      () => GitBranchService.deleteBranch(widget.path, branch),
    );
    if (result == null || !mounted) return;
    if (!result.success &&
        GitBranchService.isNotFullyMergedError(result.output)) {
      final question = context.l10n.gitBranchForceDeleteConfirm(branch);
      if (!await _confirmForceDelete([question]) || !mounted) return;
      result = await _whileBusy(
        () => GitBranchService.deleteBranch(widget.path, branch, force: true),
      );
      if (result == null || !mounted) return;
    }
    _showResult(result);
    if (result.success) await _loadBranches();
  }

  Future<void> _deleteHereAndOnOrigin(String branch) async {
    final checked = await _whileBusy(() async {
      final openPR = await GitBranchService.hasOpenPR(widget.path, branch);
      return (
        openPR: openPR,
        copies: openPR == true
            ? null
            : await GitBranchService.checkDelete(widget.path, branch),
      );
    });
    if (checked == null || !mounted) return;
    final copies = checked.copies;
    if (copies == null) {
      _showResult((
        success: false,
        output: context.l10n.gitBranchDeleteBlockedByPR(branch),
      ));
      return;
    }

    final error = copies.error;
    final doubts = [
      if (checked.openPR == null) context.l10n.gitBranchPRUnknown(branch),
      if (error != null)
        context.l10n.gitBranchCopiesUnknown(branch, error)
      else if (copies.onlyCopies > 0)
        context.l10n.gitBranchOnlyCopy(copies.onlyCopies, branch),
    ];
    if (doubts.isNotEmpty && !await _confirmForceDelete(doubts)) return;
    if (!mounted) return;

    final result = await _whileBusy(() async {
      // Forced: every commit is on another branch, or the user knows.
      final here = await GitBranchService.deleteBranch(
        widget.path,
        branch,
        force: true,
        expected: copies.localSha,
      );
      if (!here.success) return here;
      final there = await GitBranchService.deleteRemoteBranch(
        widget.path,
        branch,
        expected: copies.remoteSha,
      );
      return (
        success: there.success,
        output: there.success
            ? '${here.output}\n${there.output}'
            : '${here.output}\nRemote: ${there.output}',
      );
    });
    if (!mounted) return;
    if (result != null) _showResult(result);
    await _loadBranches();
  }

  Future<bool> _confirmForceDelete(List<String> reasons) async {
    final force = await AppDialog.show<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            Text(ctx.l10n.gitBranchForceDeleteTitle),
            const Spacer(),
            AppDialog.closeButton(ctx),
          ],
        ),
        content: SizedBox(
          width: AppDialog.widthSm,
          child: Text(reasons.join('\n\n')),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            child: Text(ctx.l10n.gitBranchForceDelete),
          ),
        ],
      ),
    );
    return force == true;
  }

  /// Runs [action] with the dialog locked. Null when it threw (the reason is on
  /// screen then) or the dialog is gone.
  Future<T?> _whileBusy<T>(Future<T> Function() action) async {
    setState(() {
      _switching = true;
      _message = null;
    });
    context.setDialogRunning(true);
    try {
      final result = await action();
      if (!mounted) return null;
      setState(() => _switching = false);
      context.setDialogRunning(false);
      return result;
    } catch (e) {
      _showError(e);
      return null;
    }
  }

  void _showResult(GitResult result) {
    setState(() {
      _message = result.output;
      _isError = !result.success;
    });
  }

  Future<void> _mergeBranch(String branch) async {
    // A reload can change it while the question is open.
    final current = _current;
    final direction = await AppDialog.show<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            Text(ctx.l10n.gitBranchMerge),
            const Spacer(),
            AppDialog.closeButton(ctx),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.arrow_back, color: Colors.blue),
              title: Text.rich(
                TextSpan(
                  children: [
                    const TextSpan(text: 'Merge '),
                    TextSpan(
                      text: branch,
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontFamily: 'monospace',
                      ),
                    ),
                    const TextSpan(text: ' into '),
                    TextSpan(
                      text: current,
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontFamily: 'monospace',
                      ),
                    ),
                  ],
                ),
              ),
              subtitle: Text(
                ctx.l10n.gitMergeIntoCurrentDesc(current, branch),
              ),
              onTap: () => Navigator.pop(ctx, 'into_current'),
              shape: RoundedRectangleBorder(
                borderRadius: AppRadius.mediumBorderRadius,
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            ListTile(
              leading: const Icon(Icons.arrow_forward, color: Colors.green),
              title: Text.rich(
                TextSpan(
                  children: [
                    const TextSpan(text: 'Merge '),
                    TextSpan(
                      text: current,
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontFamily: 'monospace',
                      ),
                    ),
                    const TextSpan(text: ' into '),
                    TextSpan(
                      text: branch,
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontFamily: 'monospace',
                      ),
                    ),
                  ],
                ),
              ),
              subtitle: Text(ctx.l10n.gitMergeIntoTargetDesc(current, branch)),
              onTap: () => Navigator.pop(ctx, 'into_target'),
              shape: RoundedRectangleBorder(
                borderRadius: AppRadius.mediumBorderRadius,
              ),
            ),
          ],
        ),
      ),
    );
    if (direction == null || !mounted) return;

    setState(() {
      _switching = true;
      _message = null;
    });
    context.setDialogRunning(true);

    try {
      final MergeResult result;
      if (direction == 'into_current') {
        result = await GitBranchService.mergeIntoCurrent(
          widget.path,
          branch,
          current,
        );
      } else {
        result = await GitBranchService.mergeIntoTarget(
          widget.path,
          current,
          branch,
        );
      }
      if (!mounted) return;
      setState(() {
        _current = result.currentBranch;
        _switching = false;
        _message = result.output;
        _isError = !result.success;
      });
      context.setDialogRunning(false);
      widget.onChanged(result.currentBranch);
    } catch (e) {
      _showError(e);
    }
    if (mounted) await _loadBranches();
  }

  Future<void> _publishBranch(String branch) async {
    setState(() {
      _switching = true;
      _message = null;
    });
    context.setDialogRunning(true);
    // Needs the same catch as _mergeBranch: publishBranch throws ProcessException
    // (not a failing exit code) when widget.path is gone — repo deleted or a
    // volume unmounted. Uncaught, _switching and setDialogRunning stay true and
    // the close button is disabled for good, so the user has to kill the app.
    try {
      final result = await GitBranchService.publishBranch(widget.path, branch);
      if (!mounted) return;
      setState(() {
        _switching = false;
        _message = result.output;
        _isError = !result.success;
      });
      context.setDialogRunning(false);
      if (result.success) _loadBranches();
    } catch (e) {
      if (mounted) {
        setState(() {
          _switching = false;
          _message = e.toString();
          _isError = true;
        });
        context.setDialogRunning(false);
      }
    }
  }

  Future<void> _pullBranch(String branch) async {
    await AppDialog.show(
      context: context,
      builder: (ctx) => widget.pullDialogBuilder(
        widget.displayName,
        widget.path,
        targetBranch: branch,
      ),
    );
    if (mounted) {
      setState(() => _message = null);
      _loadBranches();
    }
  }

  Future<void> _pruneCheck() async {
    final stale = await _whileBusy(
      () => GitBranchService.findStaleBranches(widget.path),
    );
    if (stale == null || !mounted) return;

    final error = stale.error;
    if (error != null || stale.branches.isEmpty) {
      _showResult((
        success: error == null,
        output: error == null
            ? context.l10n.gitBranchNoneStale
            : context.l10n.gitBranchFetchFailed(error),
      ));
      return;
    }

    final toDelete = await AppDialog.show<List<StaleBranch>>(
      context: context,
      builder: (ctx) => widget.pruneDialogBuilder(stale.branches),
    );
    if (toDelete == null || toDelete.isEmpty || !mounted) return;

    final result = await _whileBusy(
      () => GitBranchService.deleteBranches(widget.path, toDelete),
    );
    if (!mounted) return;
    if (result != null) {
      _showResult((
        success: result.failed.isEmpty,
        output: [
          if (result.deleted.isNotEmpty) 'Deleted: ${result.deleted.join(', ')}',
          if (result.failed.isNotEmpty) 'Failed: ${result.failed.join(', ')}',
        ].join('\n'),
      ));
    }
    await _loadBranches();
  }

  // ── Build helpers ──

  List<Widget> _buildBranchListWithDivider(
    List<String> branches, {
    bool isRemote = false,
  }) {
    final mainBranches = branches
        .where((b) => b == 'main' || b == 'master')
        .toList();
    final otherBranches = branches
        .where((b) => b != 'main' && b != 'master')
        .toList();
    return [
      ...otherBranches.map((b) => _branchTile(b, isRemote: isRemote)),
      if (otherBranches.isNotEmpty && mainBranches.isNotEmpty)
        const Divider(height: AppSpacing.md),
      ...mainBranches.map((b) => _branchTile(b, isRemote: isRemote)),
    ];
  }

  Widget _branchTile(String branch, {bool isRemote = false}) {
    final isCurrent = !isRemote && branch == _current;
    final canTap = !isCurrent && !_switching;
    return InkWell(
      onTap: canTap ? () => _checkout(branch) : null,
      mouseCursor: canTap ? SystemMouseCursors.click : SystemMouseCursors.basic,
      borderRadius: AppRadius.smallBorderRadius,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm,
          vertical: AppSpacing.md,
        ),
        child: Row(
          children: [
            Icon(
              isCurrent ? Icons.check_circle : Icons.circle_outlined,
              size: AppIconSize.lg,
              color: isCurrent ? widget.branchColor(branch) : Colors.grey,
            ),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Text(
                branch,
                style: TextStyle(
                  fontFamily: 'monospace',
                  fontSize: AppFontSize.xl,
                  fontWeight: isCurrent ? FontWeight.bold : null,
                  color: isCurrent ? widget.branchColor(branch) : null,
                ),
              ),
            ),
            if (isRemote)
              Icon(
                Icons.cloud_outlined,
                size: AppIconSize.md,
                color: Colors.grey.shade500,
              ),
            if (!isRemote && isCurrent && !_remote.contains(branch))
              IconButton(
                onPressed: _switching ? null : () => _publishBranch(branch),
                icon: const Icon(
                  GitActionIcons.publish,
                  size: AppIconSize.md,
                  color: GitActionColors.publish,
                ),
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(
                  minWidth: AppIconSize.xl,
                  minHeight: AppIconSize.xl,
                ),
                tooltip: context.l10n.gitBranchPublish(branch),
              ),
            if (!isRemote && !isCurrent) ...[
              if (!_remote.contains(branch))
                IconButton(
                  onPressed: _switching ? null : () => _publishBranch(branch),
                  icon: const Icon(
                    GitActionIcons.publish,
                    size: AppIconSize.md,
                    color: GitActionColors.publish,
                  ),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(
                    minWidth: AppIconSize.xl,
                    minHeight: AppIconSize.xl,
                  ),
                  tooltip: context.l10n.gitBranchPublish(branch),
                ),
              IconButton(
                onPressed: _switching ? null : () => _pullBranch(branch),
                icon: const Icon(
                  GitActionIcons.pull,
                  size: AppIconSize.md,
                  color: GitActionColors.pull,
                ),
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(
                  minWidth: AppIconSize.xl,
                  minHeight: AppIconSize.xl,
                ),
                tooltip: context.l10n.gitBranchPullBranch(branch),
              ),
              IconButton(
                onPressed: _switching ? null : () => _mergeBranch(branch),
                icon: const Icon(
                  GitActionIcons.pr,
                  size: AppIconSize.md,
                  color: GitActionColors.pr,
                ),
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(
                  minWidth: AppIconSize.xl,
                  minHeight: AppIconSize.xl,
                ),
                tooltip: context.l10n.gitBranchMerge,
              ),
              if (branch != 'main' && branch != 'master')
                IconButton(
                  onPressed: _switching ? null : () => _deleteBranch(branch),
                  icon: const Icon(
                    GitActionIcons.delete,
                    size: AppIconSize.md,
                    color: GitActionColors.delete,
                  ),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(
                    minWidth: AppIconSize.xl,
                    minHeight: 24,
                  ),
                  tooltip: context.l10n.gitBranchDeleteBranch,
                ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildLocalColumn() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Icon(
              Icons.account_tree,
              size: AppIconSize.md,
              color: Colors.grey.shade500,
            ),
            const SizedBox(width: AppSpacing.sm),
            Text(
              context.l10n.gitBranchLocal,
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: Colors.grey.shade500,
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        ..._buildBranchListWithDivider(_local, isRemote: false),
      ],
    );
  }

  Widget _buildRemoteColumn() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Icon(
              Icons.cloud_outlined,
              size: AppIconSize.md,
              color: Colors.grey.shade500,
            ),
            const SizedBox(width: AppSpacing.sm),
            Text(
              context.l10n.gitBranchRemote,
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: Colors.grey.shade500,
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        ..._buildBranchListWithDivider(_remote, isRemote: true),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Row(
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(context.l10n.gitBranches),
              Text(
                widget.displayName,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.outline,
                ),
              ),
            ],
          ),
          if (_current.isNotEmpty) ...[
            const SizedBox(width: AppSpacing.sm),
            Chip(
              avatar: Icon(
                Icons.check_circle,
                size: AppIconSize.md,
                color: widget.branchColor(_current),
              ),
              label: Text(
                _current,
                style: TextStyle(
                  color: widget.branchColor(_current),
                  fontFamily: 'monospace',
                  fontSize: AppFontSize.md,
                ),
              ),
              backgroundColor: widget
                  .branchColor(_current)
                  .withValues(alpha: 0.1),
              visualDensity: VisualDensity.compact,
            ),
          ],
          const SizedBox(width: AppSpacing.sm),
          TextButton.icon(
            onPressed: (_switching || _loading) ? null : _pruneCheck,
            icon: const Icon(Icons.cleaning_services, size: AppIconSize.md),
            label: Text(context.l10n.gitBranchCleanStale),
            style: TextButton.styleFrom(foregroundColor: Colors.orange),
          ),
          const SizedBox(width: AppSpacing.xs),
          TextButton.icon(
            onPressed: _switching
                ? null
                : () async {
                    final url = await GitBranchService.getRemoteUrl(
                      widget.path,
                    );
                    if (url != null) {
                      final branch = _current;
                      final isDefault = branch == 'main' || branch == 'master';
                      final target = isDefault ? url : '$url/tree/$branch';
                      await GitBranchService.openInBrowser(target);
                    }
                  },
            icon: const Icon(Icons.open_in_new, size: AppIconSize.md),
            label: Text(context.l10n.gitViewOnGithub),
          ),
          const Spacer(),
          IconButton(
            onPressed: (_switching || _loading)
                ? null
                : () {
                    setState(() => _message = null);
                    _loadBranches(fetch: true);
                  },
            icon: const Icon(
              Icons.refresh,
              color: Colors.white,
              size: AppIconSize.md,
            ),
            tooltip: context.l10n.refresh,
            style: IconButton.styleFrom(
              backgroundColor: (_switching || _loading)
                  ? Colors.grey
                  : GitActionColors.refresh,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppRadius.sm),
              ),
              minimumSize: const Size(AppIconSize.xl, AppIconSize.xl),
              padding: EdgeInsets.zero,
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          AppDialog.closeButton(context),
        ],
      ),
      content: Builder(
        builder: (context) {
          final isWide = MediaQuery.of(context).size.width > 900;
          return SizedBox(
            width: isWide ? AppDialog.widthLg : AppDialog.widthMd,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Action bar
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    FilledButton.tonalIcon(
                      onPressed: (_switching || _loading || _behindRemote == 0)
                          ? null
                          : () async {
                              await AppDialog.show(
                                context: context,
                                builder: (ctx) => widget.pullDialogBuilder(
                                  widget.displayName,
                                  widget.path,
                                ),
                              );
                              if (mounted) {
                                setState(() => _message = null);
                                _loadBranches();
                              }
                            },
                      icon: const Icon(
                        GitActionIcons.pull,
                        size: AppIconSize.md,
                      ),
                      label: Text(context.l10n.gitBranchPull),
                      style: FilledButton.styleFrom(
                        foregroundColor: GitActionColors.pull,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    // Commit slot doubles as Push: nothing to commit but local
                    // commits pending → offer the push instead of a dead button.
                    if (_needsPush)
                      FilledButton.tonalIcon(
                        onPressed: (_switching || _loading)
                            ? null
                            : _pushCurrentBranch,
                        // Same visual language as the ahead badge. Deliberately
                        // NOT GitActionIcons/Colors.push: those are Icons.commit
                        // + orange, identical to the Commit button this replaces
                        // in the same slot (see GitSyncBadge docs).
                        icon: const Icon(
                          GitSyncBadge.ahead,
                          size: AppIconSize.md,
                        ),
                        label: Text(context.l10n.push),
                        style: FilledButton.styleFrom(
                          foregroundColor: GitSyncBadge.aheadColor,
                        ),
                      )
                    else
                      FilledButton.tonalIcon(
                        onPressed: (_switching || _loading || _changedFiles == 0)
                            ? null
                            : () async {
                                await AppDialog.show(
                                  context: context,
                                  builder: (ctx) => widget.commitDialogBuilder(
                                    widget.displayName,
                                    widget.path,
                                  ),
                                );
                                if (mounted) {
                                  setState(() => _message = null);
                                  _loadBranches();
                                }
                              },
                        icon: const Icon(
                          GitActionIcons.commit,
                          size: AppIconSize.md,
                        ),
                        label: Text(context.l10n.gitBranchCommit),
                        style: FilledButton.styleFrom(
                          foregroundColor: GitActionColors.commit,
                        ),
                      ),
                    // PR button — check uncommitted changes first
                    if (_current != 'main' && _current != 'master') ...[
                      const SizedBox(width: AppSpacing.sm),
                      FilledButton.tonalIcon(
                        onPressed: _switching
                            ? null
                            : () async {
                                // Check for uncommitted changes
                                final hasChanges = _changedFiles > 0;
                                if (hasChanges) {
                                  // Open commit dialog first
                                  await AppDialog.show(
                                    context: context,
                                    builder: (ctx) =>
                                        widget.commitDialogBuilder(
                                      widget.displayName,
                                      widget.path,
                                    ),
                                  );
                                } else {
                                  // No changes — open PR dialog directly
                                  await AppDialog.show(
                                    context: context,
                                    builder: (ctx) =>
                                        widget.prDialogBuilder(
                                      widget.displayName,
                                      widget.path,
                                      _current,
                                    ),
                                  );
                                }
                                if (mounted) {
                                  setState(() => _message = null);
                                  _loadBranches();
                                }
                              },
                        icon: const Icon(GitActionIcons.prBar,
                            size: AppIconSize.md),
                        label: Text(context.l10n.gitBranchPR),
                        style: FilledButton.styleFrom(
                          foregroundColor: GitActionColors.pr,
                        ),
                      ),
                    ],
                    const SizedBox(width: AppSpacing.sm),
                    FilledButton.icon(
                      onPressed:
                          (_switching || _loading) ? null : _createBranch,
                      icon: const Icon(Icons.add, size: AppIconSize.md),
                      label: Text(context.l10n.gitBranchCreate),
                    ),
                  ],
                ),
                // Status info
                if (!_loading &&
                    (_changedFiles > 0 ||
                        _behindRemote > 0 ||
                        _aheadRemote > 0)) ...[
                  const SizedBox(height: AppSpacing.sm),
                  Row(
                    children: [
                      if (_changedFiles > 0)
                        Chip(
                          avatar: const Icon(
                            Icons.edit_note,
                            size: AppIconSize.md,
                            color: Colors.orange,
                          ),
                          label: Text(
                            context.l10n.gitBranchChanged(_changedFiles),
                            style: const TextStyle(color: Colors.orange),
                          ),
                          backgroundColor: Colors.orange.withValues(alpha: 0.1),
                          visualDensity: VisualDensity.compact,
                        ),
                      if (_changedFiles > 0 && _behindRemote > 0)
                        const SizedBox(width: AppSpacing.sm),
                      if (_behindRemote > 0)
                        Chip(
                          avatar: const Icon(
                            Icons.arrow_downward,
                            size: AppIconSize.md,
                            color: Colors.cyan,
                          ),
                          label: Text(
                            context.l10n.gitBranchBehind(_behindRemote),
                            style: const TextStyle(color: Colors.cyan),
                          ),
                          backgroundColor: Colors.cyan.withValues(alpha: 0.1),
                          visualDensity: VisualDensity.compact,
                        ),
                      if ((_changedFiles > 0 || _behindRemote > 0) &&
                          _aheadRemote > 0)
                        const SizedBox(width: AppSpacing.sm),
                      if (_aheadRemote > 0)
                        Chip(
                          avatar: const Icon(
                            GitSyncBadge.ahead,
                            size: AppIconSize.md,
                            color: GitSyncBadge.aheadColor,
                          ),
                          label: Text(
                            context.l10n.gitBranchAhead(_aheadRemote),
                            style: const TextStyle(
                              color: GitSyncBadge.aheadColor,
                            ),
                          ),
                          backgroundColor: GitSyncBadge.aheadColor.withValues(
                            alpha: 0.1,
                          ),
                          visualDensity: VisualDensity.compact,
                        ),
                    ],
                  ),
                ],
                if (!_loading && _onlyClonedBranch) ...[
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    context.l10n.gitBranchShallow,
                    style: TextStyle(color: Colors.grey.shade500),
                  ),
                ],
                const SizedBox(height: AppSpacing.md),
                if (_loading)
                  const Center(child: CircularProgressIndicator())
                else if (_switching)
                  const Center(child: CircularProgressIndicator())
                else if (isWide)
                  IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: _buildLocalColumn()),
                        if (_remote.isNotEmpty) ...[
                          const VerticalDivider(width: AppSpacing.xxl),
                          Expanded(child: _buildRemoteColumn()),
                        ],
                      ],
                    ),
                  )
                else
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _buildLocalColumn(),
                      if (_remote.isNotEmpty) ...[
                        const Divider(height: AppSpacing.xxl),
                        _buildRemoteColumn(),
                      ],
                    ],
                  ),
                if (_message != null) ...[
                  const SizedBox(height: AppSpacing.md),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(AppSpacing.sm),
                    decoration: BoxDecoration(
                      color: (_isError ? Colors.red : Colors.green).withValues(
                        alpha: 0.1,
                      ),
                      borderRadius: AppRadius.smallBorderRadius,
                    ),
                    child: Text(
                      _message!,
                      style: TextStyle(
                        color: _isError ? Colors.red : Colors.green,
                        fontFamily: 'monospace',
                        fontSize: AppFontSize.md,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}
