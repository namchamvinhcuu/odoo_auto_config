import 'dart:io';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:odoo_auto_config/models/workspace_info.dart';
import 'package:odoo_auto_config/services/git_branch_service.dart';
import 'package:odoo_auto_config/services/nginx_service.dart';
import 'package:odoo_auto_config/services/storage_service.dart';

/// Max number of repos fetching git status concurrently (worker pool size).
/// Bounds concurrent `git fetch` calls so many private-repo refreshes don't
/// trigger a credential-prompt storm or hit remote rate limits at once.
/// Value mirrors the Odoo Workspace dashboard's `_kBatchSize`, though that
/// screen still uses sequential batches, not a worker pool.
const _kBatchSize = 8;

class OtherProjectsState {
  final List<WorkspaceInfo> workspaces;
  final Map<String, String> branches;
  final Map<String, int> changedCount;
  final Map<String, int> behindCount;

  /// Local commits not yet pushed to the upstream, per repo path.
  /// Drives the "needs push" badge on the project cards.
  final Map<String, int> aheadCount;

  /// Whether the current branch has a usable upstream ref.
  /// False → the repo needs Publish, not Push, and [aheadCount] is 0.
  final Map<String, bool> hasUpstream;

  /// Commits that exist on no remote at all. Only meaningful where
  /// [hasUpstream] is false — a brand-new branch full of unpublished work.
  final Map<String, int> unpublishedCount;
  final Map<String, bool> fetchFailed;

  const OtherProjectsState({
    this.workspaces = const [],
    this.branches = const {},
    this.changedCount = const {},
    this.behindCount = const {},
    this.aheadCount = const {},
    this.hasUpstream = const {},
    this.unpublishedCount = const {},
    this.fetchFailed = const {},
  });

  OtherProjectsState copyWith({
    List<WorkspaceInfo>? workspaces,
    Map<String, String>? branches,
    Map<String, int>? changedCount,
    Map<String, int>? behindCount,
    Map<String, int>? aheadCount,
    Map<String, bool>? hasUpstream,
    Map<String, int>? unpublishedCount,
    Map<String, bool>? fetchFailed,
  }) {
    return OtherProjectsState(
      workspaces: workspaces ?? this.workspaces,
      branches: branches ?? this.branches,
      changedCount: changedCount ?? this.changedCount,
      behindCount: behindCount ?? this.behindCount,
      aheadCount: aheadCount ?? this.aheadCount,
      hasUpstream: hasUpstream ?? this.hasUpstream,
      unpublishedCount: unpublishedCount ?? this.unpublishedCount,
      fetchFailed: fetchFailed ?? this.fetchFailed,
    );
  }
}

class OtherProjectsNotifier extends AsyncNotifier<OtherProjectsState> {
  @override
  Future<OtherProjectsState> build() async {
    final workspaces = await _loadWorkspaces();
    final initialState = OtherProjectsState(workspaces: workspaces);
    // Schedule branch loading after state is set
    Future.microtask(() => loadBranches(workspaces));
    return initialState;
  }

  Future<List<WorkspaceInfo>> _loadWorkspaces() async {
    final json = await StorageService.loadWorkspaces();
    final workspaces = json.map((j) => WorkspaceInfo.fromJson(j)).toList();
    workspaces.sort((a, b) {
      if (a.favourite != b.favourite) return a.favourite ? -1 : 1;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return workspaces;
  }

  /// Reloads the list and measures the git status of every repo again.
  Future<void> reload() async {
    final workspaces = await _loadWorkspaces();
    state = AsyncData(OtherProjectsState(workspaces: workspaces));
    loadBranches(workspaces);
  }

  /// Reloads the list after a change of the config, here or in another window.
  /// Repos that stay listed keep their git status; only new ones are measured.
  Future<void> reloadList() async {
    final workspaces = await _loadWorkspaces();
    final current = state.valueOrNull ?? const OtherProjectsState();
    final known = {for (final w in current.workspaces) w.path};
    final listed = {for (final w in workspaces) w.path};
    Map<String, V> kept<V>(Map<String, V> values) => {
          for (final MapEntry(:key, :value) in values.entries)
            if (listed.contains(key)) key: value,
        };
    state = AsyncData(OtherProjectsState(
      workspaces: workspaces,
      branches: kept(current.branches),
      changedCount: kept(current.changedCount),
      behindCount: kept(current.behindCount),
      aheadCount: kept(current.aheadCount),
      hasUpstream: kept(current.hasUpstream),
      unpublishedCount: kept(current.unpublishedCount),
      fetchFailed: kept(current.fetchFailed),
    ));
    loadBranches(
        [for (final w in workspaces) if (!known.contains(w.path)) w]);
  }

  @visibleForTesting
  Future<void> loadBranches(List<WorkspaceInfo> workspaces) async {
    // Concurrency-capped worker pool instead of sequential batches: each worker
    // picks up the next repo as soon as it's free, rather than every repo in
    // batch N waiting for the slowest repo in batch N-1 (`git fetch` is network
    // I/O, so 4 sequential batches paid ~4x their slowest single batch in total
    // wall time). Still bounds concurrent fetches via _kBatchSize (see its doc
    // comment). Safe against the behind-count clobber race because
    // loadBranchStatus merges only its own path into the latest state.
    var next = 0;
    Future<void> worker() async {
      while (next < workspaces.length) {
        final path = workspaces[next++].path;
        // loadBranchStatus catches its own git-call errors internally; this
        // guards the rarer case of it throwing before reaching that point
        // (e.g. the existsSync check below) so one bad repo can never stop
        // the pool from picking up the rest.
        try {
          await loadBranchStatus(path);
        } catch (e) {
          debugPrint('[OtherProjectsProvider] loadBranchStatus threw for $path: $e');
        }
      }
    }

    final workerCount =
        workspaces.length < _kBatchSize ? workspaces.length : _kBatchSize;
    await Future.wait(List.generate(workerCount, (_) => worker()));
  }

  Future<void> loadBranchStatus(String path) async {
    if (state.valueOrNull == null) return;

    bool isGitRepo;
    try {
      isGitRepo = Directory(p.join(path, '.git')).existsSync();
    } catch (e) {
      debugPrint('[OtherProjectsProvider] existsSync failed for $path: $e');
      return;
    }
    if (!isGitRepo) return;

    // Compute values for THIS path only into locals. Don't snapshot the whole
    // state up-front and write it back wholesale — the git calls below each
    // await (yielding the event loop), so a concurrent loadBranchStatus for
    // another repo could finish in between and its stale snapshot would clobber
    // our fresh result (and vice-versa). We merge a single key at the end.
    String? branchValue;
    int? changedValue;
    int? behindValue;
    int? aheadValue;
    bool? hasUpstreamValue;
    int? unpublishedValue;
    bool? fetchFailedValue;

    try {
      // Local status (branch + changed files) via the shared helper — do NOT
      // inline the git commands here, they are measured identically elsewhere.
      final local = await GitBranchService.loadLocalStatus(path);
      if (local.branch.isNotEmpty) branchValue = local.branch;
      changedValue = local.changedFiles;

      // Fetch + re-measure divergence as ONE unit: measuring behind without
      // fetching first reads a stale remote-tracking ref and reports 0.
      // Every count is always assigned — a `0` from "no upstream" must overwrite
      // the previous branch's number, because leaving these null means "keep the
      // old map" in copyWith and the badge would stay stale after a switch.
      // fetchFailed is separate: upstream still exists then, rev-list exits 0.
      final fetched = await GitBranchService.fetchThenDiverge(path);
      fetchFailedValue = fetched.fetchFailed;
      behindValue = fetched.divergence.behind;
      aheadValue = fetched.divergence.ahead;
      hasUpstreamValue = fetched.divergence.hasUpstream;

      // Commits that exist on no remote at all. Only meaningful when the branch
      // has no upstream — that repo needs Publish, and `ahead` is 0 there.
      //
      // Gate + count live together in loadPublishableCount — the Odoo Workspace
      // tile reads the same number from the same place, so the two screens cannot
      // end up with different ideas of when Publish is offered.
      unpublishedValue = await GitBranchService.loadPublishableCount(
        path,
        hasUpstream: fetched.divergence.hasUpstream,
        branch: local.branch,
      );
    } catch (e) {
      debugPrint('[OtherProjectsProvider] git status failed for $path: $e');
    }

    // Re-read the latest state and merge only THIS path's keys, so concurrent
    // updates for other repos are preserved instead of being overwritten.
    final latest = state.valueOrNull;
    if (latest == null) return;
    state = AsyncData(latest.copyWith(
      branches: branchValue == null
          ? null
          : {...latest.branches, path: branchValue},
      changedCount: changedValue == null
          ? null
          : {...latest.changedCount, path: changedValue},
      behindCount: behindValue == null
          ? null
          : {...latest.behindCount, path: behindValue},
      aheadCount: aheadValue == null
          ? null
          : {...latest.aheadCount, path: aheadValue},
      hasUpstream: hasUpstreamValue == null
          ? null
          : {...latest.hasUpstream, path: hasUpstreamValue},
      unpublishedCount: unpublishedValue == null
          ? null
          : {...latest.unpublishedCount, path: unpublishedValue},
      fetchFailed: fetchFailedValue == null
          ? null
          : {...latest.fetchFailed, path: fetchFailedValue},
    ));
  }

  /// The workspace as last loaded: every change made here reloads the list.
  /// Null for an empty path: entries without one are not the same entry.
  WorkspaceInfo? listed(String path) => state.valueOrNull?.workspaces
      .where((w) => path.isNotEmpty && w.path == path)
      .firstOrNull;

  /// Refuses a folder that is already listed: replacing its entry would drop the
  /// nginx link.
  Future<PatchResult> addWorkspace(WorkspaceInfo workspace) async {
    final result =
        await StorageService.addEntry('workspaces', workspace.toJson());
    await reloadList();
    return result;
  }

  /// Saves only what differs between [old] and [updated], in one write: [old] may
  /// be older than what another window saved.
  Future<PatchResult> updateWorkspace(
      WorkspaceInfo old, WorkspaceInfo updated) async {
    final result = await StorageService.patchEntry('workspaces', old.path,
        StorageService.changedKeys(old.toJson(), updated.toJson()));
    await reloadList();
    return result;
  }

  /// The workspace is removed even when its nginx cleanup fails: [warning] when
  /// the cleanup was only partly applied, [error] when it did not happen.
  Future<({String? warning, String? error})> deleteWorkspace(
      WorkspaceInfo workspace,
      {bool deleteFiles = false}) async {
    String? warning;
    String? error;
    // Another window may have set or removed nginx since [workspace] was loaded.
    // An unreadable config loads as an empty list, which says nothing.
    final workspaces = await _loadWorkspaces();
    final saved = StorageService.isConfigUnreadable
        ? workspace
        // Entries without a path (hand-edited config) are not the same entry.
        : workspaces
            .where((w) => w.path.isNotEmpty && w.path == workspace.path)
            .firstOrNull;
    if (saved != null && saved.hasNginx) {
      try {
        warning = await NginxService.removeNginx(saved.nginxSubdomain!);
      } catch (e) {
        debugPrint('[OtherProjectsProvider] nginx cleanup failed for ${workspace.path}: $e');
        error = e.toString();
      }
    }
    if (deleteFiles) {
      try {
        final dir = Directory(workspace.path);
        if (await dir.exists()) await dir.delete(recursive: true);
      } catch (e) {
        debugPrint('[OtherProjectsProvider] delete ${workspace.path} failed: $e');
        error = [?error, e.toString()].join('\n');
      }
    }
    await StorageService.removeWorkspace(workspace.path);
    await reloadList();
    return (warning: warning, error: error);
  }

  Future<PatchResult> toggleFavourite(WorkspaceInfo workspace) =>
      updateWorkspace(
          workspace, workspace.copyWith(favourite: !workspace.favourite));
}

final otherProjectsProvider =
    AsyncNotifierProvider<OtherProjectsNotifier, OtherProjectsState>(
        OtherProjectsNotifier.new);
