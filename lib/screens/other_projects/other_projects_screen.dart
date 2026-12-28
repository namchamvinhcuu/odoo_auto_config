import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:odoo_auto_config/constants/app_constants.dart';
import 'package:odoo_auto_config/l10n/l10n_extension.dart';
import 'package:odoo_auto_config/models/workspace_info.dart';
import 'package:odoo_auto_config/providers/odoo_projects_provider.dart';
import 'package:odoo_auto_config/providers/other_projects_provider.dart';
import 'package:odoo_auto_config/services/storage_service.dart';
import 'package:odoo_auto_config/widgets/clone_repository_dialog.dart';
import 'package:odoo_auto_config/widgets/nginx_removal_message.dart';
import 'package:odoo_auto_config/widgets/save_problem.dart';
import 'import_workspace_dialog.dart';
import 'other_project_grid_view.dart';
import 'other_project_list_view.dart';
import 'other_projects_git_actions.dart';
import 'other_projects_nginx_actions.dart';
import 'other_projects_open_actions.dart';
import 'other_projects_styles.dart';

// Uncommitted changes, or committed locally but not pushed yet (either on an
// existing upstream, or on a branch that has never been published). Top-level
// (not a method) so it can be unit-tested without spinning up the screen and
// its real StorageService I/O.
bool hasPendingGitWork(WorkspaceInfo w, OtherProjectsState state) {
  return (state.changedCount[w.path] ?? 0) > 0 ||
      (state.aheadCount[w.path] ?? 0) > 0 ||
      (state.unpublishedCount[w.path] ?? 0) > 0;
}

// Commits on the remote that aren't local yet — top-level for the same
// unit-testability reason as [hasPendingGitWork].
bool needsPull(WorkspaceInfo w, OtherProjectsState state) {
  return (state.behindCount[w.path] ?? 0) > 0;
}

class OtherProjectsScreen extends ConsumerStatefulWidget {
  const OtherProjectsScreen({super.key});

  @override
  ConsumerState<OtherProjectsScreen> createState() =>
      _OtherProjectsScreenState();
}

class _OtherProjectsScreenState extends ConsumerState<OtherProjectsScreen>
    with
        OtherProjectsGitActions,
        OtherProjectsNginxActions,
        OtherProjectsOpenActions {
  static const _favKey = 'otherProjectsFavouritesOnly';
  static const _gitPendingKey = 'otherProjectsGitPendingOnly';
  static const _pullPendingKey = 'otherProjectsPullPendingOnly';

  final _searchController = TextEditingController();
  String _filterType = '';
  String? _selectedPath;
  bool _favouritesOnly = false;
  bool _gitPendingOnly = false;
  bool _pullPendingOnly = false;

  @override
  void initState() {
    super.initState();
    _loadFavouritesOnly();
    _loadGitPendingOnly();
    _loadPullPendingOnly();
  }

  Future<void> _loadFavouritesOnly() async {
    final settings = await StorageService.loadSettings();
    final value = settings[_favKey] as bool? ?? false;
    if (mounted && value != _favouritesOnly) {
      setState(() => _favouritesOnly = value);
    }
  }

  Future<void> _setFavouritesOnly(bool value) async {
    setState(() => _favouritesOnly = value);
    await StorageService.updateSettings((settings) {
      settings[_favKey] = value;
    });
  }

  Future<void> _loadGitPendingOnly() async {
    final settings = await StorageService.loadSettings();
    final value = settings[_gitPendingKey] as bool? ?? false;
    if (mounted && value != _gitPendingOnly) {
      setState(() => _gitPendingOnly = value);
    }
  }

  Future<void> _setGitPendingOnly(bool value) async {
    setState(() => _gitPendingOnly = value);
    await StorageService.updateSettings((settings) {
      settings[_gitPendingKey] = value;
    });
    // Turning the filter ON should show up-to-date results, not whatever
    // ahead/changed/unpublished counts happened to be loaded last.
    if (value && mounted) {
      await ref.read(otherProjectsProvider.notifier).reload();
    }
  }

  Future<void> _loadPullPendingOnly() async {
    final settings = await StorageService.loadSettings();
    final value = settings[_pullPendingKey] as bool? ?? false;
    if (mounted && value != _pullPendingOnly) {
      setState(() => _pullPendingOnly = value);
    }
  }

  Future<void> _setPullPendingOnly(bool value) async {
    setState(() => _pullPendingOnly = value);
    await StorageService.updateSettings((settings) {
      settings[_pullPendingKey] = value;
    });
    // Same reasoning as _setGitPendingOnly: refresh before filtering so a
    // newly-behind branch shows up immediately.
    if (value && mounted) {
      await ref.read(otherProjectsProvider.notifier).reload();
    }
  }

  List<WorkspaceInfo> _applyFilter(
    List<WorkspaceInfo> workspaces,
    OtherProjectsState state,
  ) {
    final q = _searchController.text.toLowerCase();
    return workspaces.where((w) {
      final matchSearch =
          q.isEmpty ||
          w.name.toLowerCase().contains(q) ||
          w.path.toLowerCase().contains(q) ||
          w.type.toLowerCase().contains(q) ||
          w.description.toLowerCase().contains(q);
      final matchType =
          _filterType.isEmpty || w.type.toLowerCase() == _filterType;
      final matchFavourite = !_favouritesOnly || w.favourite;
      final matchGitPending = !_gitPendingOnly || hasPendingGitWork(w, state);
      final matchPullPending = !_pullPendingOnly || needsPull(w, state);
      return matchSearch &&
          matchType &&
          matchFavourite &&
          matchGitPending &&
          matchPullPending;
    }).toList();
  }

  Set<String> _allTypes(List<WorkspaceInfo> workspaces) =>
      workspaces.map((w) => w.type).where((t) => t.isNotEmpty).toSet();

  // The notifier is read before each dialog: a tab switch under the dialog
  // disposes this screen, and the change must still be saved.

  Future<void> _importWorkspace() async {
    final notifier = ref.read(otherProjectsProvider.notifier);
    final result = await AppDialog.show<WorkspaceInfo>(
      context: context,
      builder: (ctx) => const ImportWorkspaceDialog(),
    );
    if (result != null) {
      final saved = await notifier.addWorkspace(result);
      if (mounted) context.showSaveProblem(saved);
    }
  }

  Future<void> _cloneRepository() async {
    final notifier = ref.read(otherProjectsProvider.notifier);
    final result = await AppDialog.show<CloneRepositoryResult>(
      context: context,
      builder: (ctx) => const CloneRepositoryDialog(),
    );
    if (result != null) {
      final workspace = WorkspaceInfo(
        name: result.repoName,
        path: result.targetDir,
        type: result.detectedType,
        description: result.description,
        createdAt: DateTime.now().toIso8601String(),
      );
      final saved = await notifier.addWorkspace(workspace);
      if (saved == PatchResult.conflict) {
        // Listed before, its folder was deleted and is now cloned again.
        notifier.loadBranchStatus(workspace.path);
      }
      if (mounted && !context.showSaveProblem(saved)) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.l10n.clonedAndAdded(workspace.name))),
        );
      }
    }
  }

  Future<void> _editWorkspace(WorkspaceInfo workspace) async {
    final notifier = ref.read(otherProjectsProvider.notifier);
    final result = await AppDialog.show<WorkspaceInfo>(
      context: context,
      builder: (ctx) => ImportWorkspaceDialog(existing: workspace),
    );
    if (result != null) {
      // Preserve favourite and nginxSubdomain from original
      final updated = result.copyWith(
        favourite: workspace.favourite,
        nginxSubdomain: workspace.nginxSubdomain != null
            ? () => workspace.nginxSubdomain
            : null,
      );
      final saved = await notifier.updateWorkspace(workspace, updated);
      if (mounted) context.showSaveProblem(saved);
      if (saved != PatchResult.patched) return;
      final port = updated.port;
      // Another window may have changed the nginx link meanwhile; the save has
      // just reloaded the list.
      final entry = notifier.listed(updated.path);
      if (entry != null &&
          entry.hasNginx &&
          port != null &&
          port != workspace.port) {
        await updateNginxPort(entry.nginxSubdomain!, workspace.port, port);
      }
    }
  }

  Future<void> _toggleFavourite(WorkspaceInfo ws) async {
    final saved =
        await ref.read(otherProjectsProvider.notifier).toggleFavourite(ws);
    if (mounted) context.showSaveProblem(saved);
  }

  Future<void> _remove(WorkspaceInfo workspace) async {
    final notifier = ref.read(otherProjectsProvider.notifier);
    final confirmed = await AppDialog.show<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            Text(context.l10n.wsDeleteTitle),
            const Spacer(),
            AppDialog.closeButton(ctx),
          ],
        ),
        content: Text(context.l10n.wsDeleteConfirm(workspace.name)),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            child: Text(context.l10n.delete),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      final (:nginx, :error) = await notifier.deleteWorkspace(workspace);
      if (!mounted) return;
      if (error != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(context.l10n.nginxFailed(error)),
            backgroundColor: Colors.red,
          ),
        );
      } else if (nginx?.warning != null || nginx?.keptAs != null) {
        context.showNginxRemoval(nginx!.domain, nginx);
      }
    }
  }

  Widget _buildListView(
    List<WorkspaceInfo> filtered,
    OtherProjectsState state,
  ) {
    return OtherProjectListView(
      workspaces: filtered,
      state: state,
      onToggleFavourite: _toggleFavourite,
      onGitPull: runGitPull,
      onGitCommit: runGitCommit,
      onGitPush: runGitPush,
      onGitPublish: runGitPublish,
      onOpenInVscode: (ws) => openInVscode(ws.path),
      onOpenInVisualStudio: (ws) => openInVisualStudio(ws.path),
      onOpenInFileManager: (ws) => openInFileManager(ws.path),
      onOpenInTerminal: (ws) => openInTerminal(ws.path),
      onEdit: _editWorkspace,
      onSetupNginx: setupNginx,
      onRemoveNginx: removeNginx,
      onRemove: _remove,
      onSwitchBranch: switchBranch,
      branchColor: branchColor,
      iconForType: iconForType,
      colorForType: colorForType,
    );
  }

  Widget _buildGridView(
    List<WorkspaceInfo> filtered,
    OtherProjectsState state,
  ) {
    return OtherProjectGridView(
      workspaces: filtered,
      state: state,
      selectedPath: _selectedPath,
      onToggleFavourite: _toggleFavourite,
      onGitPull: runGitPull,
      onGitCommit: runGitCommit,
      onGitPush: runGitPush,
      onGitPublish: runGitPublish,
      onSelect: (ws) => setState(() => _selectedPath = _selectedPath == ws.path ? null : ws.path),
      onOpenInVscode: (ws) => openInVscode(ws.path),
      onOpenInVisualStudio: (ws) => openInVisualStudio(ws.path),
      onOpenInFileManager: (ws) => openInFileManager(ws.path),
      onOpenInTerminal: (ws) => openInTerminal(ws.path),
      onEdit: _editWorkspace,
      onSetupNginx: setupNginx,
      onRemoveNginx: removeNginx,
      onRemove: _remove,
      onSwitchBranch: switchBranch,
      branchColor: branchColor,
      colorForType: colorForType,
    );
  }

  @override
  Widget build(BuildContext context) {
    final asyncState = ref.watch(otherProjectsProvider);
    final isGridView =
        ref.watch(odooProjectsProvider).valueOrNull?.gridView ?? true;
    // Pull-all acts on exactly what the "need pull" filter is showing.
    final loaded = asyncState.valueOrNull;
    final pullTargets = _pullPendingOnly && loaded != null
        ? _applyFilter(
            loaded.workspaces,
            loaded,
          ).where((w) => needsPull(w, loaded)).toList()
        : const <WorkspaceInfo>[];

    return Padding(
      padding: AppSpacing.screenPadding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.workspaces, size: AppIconSize.xl),
              const SizedBox(width: AppSpacing.md),
              Text(
                context.l10n.wsTitle,
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const Spacer(),
              IconButton(
                onPressed: () =>
                    ref.read(odooProjectsProvider.notifier).toggleGridView(),
                icon: Icon(isGridView ? Icons.view_list : Icons.grid_view),
                tooltip: isGridView
                    ? context.l10n.wsViewList
                    : context.l10n.wsViewGrid,
              ),
              FilledButton.icon(
                onPressed: _importWorkspace,
                icon: const Icon(Icons.add),
                label: Text(context.l10n.import_),
              ),
              const SizedBox(width: AppSpacing.sm),
              FilledButton.icon(
                onPressed: _cloneRepository,
                icon: const Icon(Icons.download),
                label: const Text('Clone Repo'),
              ),
              const SizedBox(width: AppSpacing.sm),
              IconButton.filled(
                onPressed: () =>
                    ref.read(otherProjectsProvider.notifier).reload(),
                icon: const Icon(Icons.refresh),
                tooltip: context.l10n.refresh,
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            context.l10n.wsSubtitle,
            style: Theme.of(
              context,
            ).textTheme.bodyMedium?.copyWith(color: Colors.grey),
          ),
          const SizedBox(height: AppSpacing.lg),
          // Search + type filter
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _searchController,
                  decoration: InputDecoration(
                    hintText: context.l10n.wsSearchHint,
                    prefixIcon: const Icon(Icons.search),
                    border: const OutlineInputBorder(),
                    isDense: true,
                    suffixIcon: _searchController.text.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.clear),
                            onPressed: () {
                              _searchController.clear();
                              setState(() {});
                            },
                          )
                        : null,
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              ),
              if (asyncState.valueOrNull != null &&
                  _allTypes(asyncState.valueOrNull!.workspaces).isNotEmpty) ...[
                const SizedBox(width: AppSpacing.md),
                PopupMenuButton<String>(
                  icon: Badge(
                    isLabelVisible: _filterType.isNotEmpty,
                    child: const Icon(Icons.filter_list),
                  ),
                  tooltip: context.l10n.wsFilterByType,
                  onSelected: (type) {
                    setState(() {
                      _filterType = _filterType == type ? '' : type;
                    });
                  },
                  itemBuilder: (ctx) => [
                    if (_filterType.isNotEmpty)
                      PopupMenuItem(
                        value: '',
                        child: Text(context.l10n.wsShowAll),
                      ),
                    ..._allTypes(asyncState.valueOrNull!.workspaces).map(
                      (t) => PopupMenuItem(
                        value: t.toLowerCase(),
                        child: Row(
                          children: [
                            Icon(
                              iconForType(t),
                              size: AppIconSize.md,
                              color: colorForType(t),
                            ),
                            const SizedBox(width: AppSpacing.sm),
                            Text(t),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ],
              const SizedBox(width: AppSpacing.sm),
              IconButton(
                onPressed: () => _setFavouritesOnly(!_favouritesOnly),
                icon: Icon(
                  _favouritesOnly ? Icons.star : Icons.star_border,
                  color: _favouritesOnly ? Colors.amber : null,
                ),
                tooltip: context.l10n.showFavouritesOnly,
              ),
              IconButton(
                onPressed: () => _setGitPendingOnly(!_gitPendingOnly),
                icon: Icon(
                  Icons.pending_actions,
                  color: _gitPendingOnly ? GitSyncBadge.changedColor : null,
                ),
                tooltip: context.l10n.showGitPendingOnly,
              ),
              IconButton(
                onPressed: () => _setPullPendingOnly(!_pullPendingOnly),
                icon: Icon(
                  Icons.arrow_circle_down,
                  color: _pullPendingOnly ? GitSyncBadge.behindColor : null,
                ),
                tooltip: context.l10n.showPullPendingOnly,
              ),
              if (pullTargets.isNotEmpty) ...[
                const SizedBox(width: AppSpacing.sm),
                FilledButton.tonalIcon(
                  onPressed: () => pullAll(pullTargets),
                  icon: const Icon(Icons.download),
                  label: Text(context.l10n.pullAllProjects(pullTargets.length)),
                ),
              ],
            ],
          ),
          const SizedBox(height: AppSpacing.lg),
          asyncState.when(
            loading: () => const Expanded(
              child: Center(child: CircularProgressIndicator()),
            ),
            error: (err, _) =>
                Expanded(child: Center(child: Text(err.toString()))),
            data: (state) {
              final workspaces = state.workspaces;
              final filtered = _applyFilter(workspaces, state);
              if (workspaces.isEmpty) {
                return Expanded(
                  child: Center(child: Text(context.l10n.wsEmpty)),
                );
              }
              if (filtered.isEmpty) {
                return Expanded(
                  child: Center(child: Text(context.l10n.wsNoMatch)),
                );
              }
              return Expanded(
                child: isGridView
                    ? _buildGridView(filtered, state)
                    : _buildListView(filtered, state),
              );
            },
          ),
        ],
      ),
    );
  }
}
