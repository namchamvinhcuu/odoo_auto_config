import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:odoo_auto_config/constants/app_constants.dart';
import 'package:odoo_auto_config/models/project_info.dart';
import 'package:odoo_auto_config/l10n/l10n_extension.dart';
import 'package:odoo_auto_config/providers/odoo_projects_provider.dart';
import 'package:odoo_auto_config/providers/odoo_servers_provider.dart';
import 'package:odoo_auto_config/services/nginx_service.dart';
import 'package:odoo_auto_config/services/odoo_conf_service.dart';
import 'package:odoo_auto_config/services/platform_service.dart';
import 'package:odoo_auto_config/services/project_ports.dart';
import 'package:odoo_auto_config/services/storage_service.dart';
import 'package:odoo_auto_config/widgets/nginx_removal_message.dart';
import 'package:odoo_auto_config/widgets/nginx_setup_dialog.dart';
import 'package:odoo_auto_config/widgets/save_problem.dart';
import 'package:odoo_auto_config/widgets/vscode_install_dialog.dart';
import 'package:odoo_auto_config/screens/home_screen.dart';
import 'package:odoo_auto_config/screens/odoo_workspace/odoo_workspace_dialog.dart';
import 'package:odoo_auto_config/screens/quick_create_screen.dart';
import 'git_commit_dialog.dart';
import 'git_pull_dialog.dart';
import 'import_project_dialog.dart';
import 'project_info_dialog.dart';
import 'odoo_project_grid_view.dart';
import 'odoo_project_list_view.dart';
import 'selective_pull_dialog.dart';

class OdooProjectsScreen extends ConsumerStatefulWidget {
  const OdooProjectsScreen({super.key});

  @override
  ConsumerState<OdooProjectsScreen> createState() => _OdooProjectsScreenState();
}

class _OdooProjectsScreenState extends ConsumerState<OdooProjectsScreen> {
  static const _favKey = 'odooProjectsFavouritesOnly';

  final _searchController = TextEditingController();
  String? _selectedPath;
  bool _favouritesOnly = false;

  @override
  void initState() {
    super.initState();
    _loadFavouritesOnly();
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

  List<ProjectInfo> _applyFilter(List<ProjectInfo> projects) {
    final q = _searchController.text.toLowerCase();
    return projects.where((p) {
      final matchSearch =
          q.isEmpty ||
          p.name.toLowerCase().contains(q) ||
          p.path.toLowerCase().contains(q) ||
          p.description.toLowerCase().contains(q) ||
          p.httpPort.toString().contains(q);
      final matchFavourite = !_favouritesOnly || p.favourite;
      return matchSearch && matchFavourite;
    }).toList();
  }

  Future<void> _quickCreate() async {
    // Whatever way it is closed, the list is up to date: it saves through the
    // provider.
    await AppDialog.show<void>(
      context: context,
      builder: (ctx) => const QuickCreateDialog(),
    );
  }

  Future<void> _importProject() async {
    final notifier = ref.read(odooProjectsProvider.notifier); // see _setupNginx
    final result = await AppDialog.show<ProjectInfo>(
      context: context,
      builder: (ctx) => const ImportProjectDialog(),
    );
    if (result != null) {
      final conflict = await notifier.checkPortConflict(result);
      if (conflict != null) {
        if (mounted) _showError(conflict);
        return;
      }
      final saved = await notifier.addProject(result);
      if (mounted) context.showSaveProblem(saved);
    }
  }

  Future<void> _openInBrowser(ProjectInfo proj) async {
    final url = 'https://${await NginxService.siteDomain(proj.nginxSubdomain!)}';
    try {
      if (Platform.isMacOS) {
        await Process.run('open', [url], runInShell: true);
      } else if (Platform.isWindows) {
        await Process.run('cmd', ['/c', 'start', url], runInShell: true);
      } else {
        await Process.run('xdg-open', [url], runInShell: true);
      }
    } catch (_) {}
  }

  Future<void> _openInFileManager(String path) async {
    try {
      if (Platform.isMacOS) {
        await Process.run('open', [path], runInShell: true);
      } else if (Platform.isWindows) {
        await Process.run('explorer', [path], runInShell: true);
      } else {
        await Process.run('xdg-open', [path], runInShell: true);
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.l10n.couldNotOpen(path))),
        );
      }
    }
  }

  Future<void> _openInTerminal(String path) async {
    final ok = await PlatformService.openInTerminal(path);
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.l10n.couldNotOpenTerminal)),
      );
    }
  }

  Future<void> _openInVscode(String path) async {
    final installed = await PlatformService.isVscodeInstalled();
    if (!installed) {
      if (!mounted) return;
      AppDialog.show(
        context: context,
        builder: (ctx) => const VscodeInstallDialog(),
      );
      return;
    }
    final ok = await PlatformService.openInVscode(path);
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.l10n.couldNotOpenVscode)),
      );
    }
  }

  void _runGitPull(ProjectInfo project) {
    // Detect script: .sh for macOS/Linux, .ps1 for Windows
    final shPath = p.join(project.path, 'git-repositories.sh');
    final ps1Path = p.join(project.path, 'git-repositories.ps1');
    final scriptPath = Platform.isWindows
        ? (File(ps1Path).existsSync() ? ps1Path : null)
        : (File(shPath).existsSync() ? shPath : null);
    if (scriptPath == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.l10n.gitPullNoScript)),
      );
      return;
    }
    AppDialog.show(
      context: context,
      builder: (ctx) => GitPullDialog(
        projectName: project.name,
        projectPath: project.path,
        scriptPath: scriptPath,
      ),
    );
  }

  void _runGitCommit(ProjectInfo project) {
    if (!Directory(project.path).existsSync()) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.l10n.couldNotOpen(project.path))),
      );
      return;
    }
    AppDialog.show(
      context: context,
      builder: (ctx) => GitCommitDialog(
        projectName: project.name,
        projectPath: project.path,
      ),
    );
  }

  void _openWorkspaceView(ProjectInfo project) {
    if (!Directory(project.path).existsSync()) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.l10n.couldNotOpen(project.path))),
      );
      return;
    }
    AppDialog.show(
      context: context,
      builder: (ctx) => OdooWorkspaceDialog(
        projectName: project.name,
        projectPath: project.path,
        nginxSubdomain: project.nginxSubdomain,
      ),
    );
  }

  void _runSelectivePull(ProjectInfo project) {
    final addonsDir = Directory(p.join(project.path, 'addons'));
    if (!addonsDir.existsSync()) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.l10n.gitNoReposFound)),
      );
      return;
    }
    AppDialog.show(
      context: context,
      builder: (ctx) => SelectivePullDialog(
        projectName: project.name,
        projectPath: project.path,
      ),
    );
  }

  void _showError(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), backgroundColor: Colors.red),
    );
  }

  /// Writes the ports of [proj] into its odoo.conf. Only a port that changed is
  /// worth a warning. Returns which ports the server will use.
  Future<({bool http, bool longpolling})> _updateOdooConf(ProjectInfo proj,
      {required bool httpChanged, required bool lpChanged}) async {
    try {
      final found = await OdooConfService.updatePorts(
        proj.path,
        httpPort: proj.httpPort,
        longpollingPort: proj.longpollingPort,
      );
      final launchHttp = found.launchHttpPort;
      final launchLp = found.launchLongpollingPort;
      final taken = (
        http: launchHttp == null ? found.http : launchHttp == proj.httpPort,
        longpolling: launchLp == null
            ? found.longpolling
            : launchLp == proj.longpollingPort,
      );
      final fixedPorts = [
        if (httpChanged && launchHttp != null && launchHttp != proj.httpPort)
          launchHttp,
        if (lpChanged && launchLp != null && launchLp != proj.longpollingPort)
          launchLp,
      ];
      for (final port in fixedPorts) {
        debugPrint('[OdooProjectsScreen] launch.json of ${proj.path} fixes a port to $port');
        if (mounted) _showError(context.l10n.odooPortFixedByLaunchJson(port));
      }
      final outside = found.outsideConf;
      if (outside != null) {
        if ((taken.http || !httpChanged) && (taken.longpolling || !lpChanged)) {
          return taken;
        }
        debugPrint('[OdooProjectsScreen] odoo.conf outside ${proj.path} not edited: $outside');
        if (mounted) _showError(context.l10n.odooConfOutsideProject(outside));
        return taken;
      }
      final missing = [
        if (!found.http && httpChanged) 'http_port',
        if (!found.longpolling && lpChanged) 'longpolling_port / gevent_port',
      ];
      if (missing.isNotEmpty) {
        debugPrint('[OdooProjectsScreen] odoo.conf of ${proj.path} has no line for: $missing');
        if (mounted) _showError(context.l10n.odooConfPortLineMissing(missing.join(', ')));
      }
      return taken;
    } catch (e) {
      debugPrint('[OdooProjectsScreen] odoo.conf update failed for ${proj.path}: $e');
      if (mounted) _showError(context.l10n.odooConfUpdateFailed(e.toString()));
      return (http: false, longpolling: false);
    }
  }

  /// Returns whether nginx now serves the new ports.
  Future<bool> _updateNginxConf(String subdomain, int httpPort, int lpPort) async {
    try {
      final warning = await NginxService.updateOdooPorts(
        subdomain: subdomain,
        httpPort: httpPort,
        longpollingPort: lpPort,
      );
      if (warning != null && mounted) {
        _showError(context.l10n.nginxNotFullyApplied(warning));
      }
      return warning == null;
    } on NginxPortsUnclearException catch (e) {
      debugPrint('[OdooProjectsScreen] $e');
      if (mounted) {
        _showError(context.l10n.nginxPortsUnclear(e.fileName, e.wanted));
      }
      return false;
    } catch (e) {
      debugPrint('[OdooProjectsScreen] nginx conf update failed for $subdomain: $e');
      if (mounted) _showError(context.l10n.nginxFailed(e.toString()));
      return false;
    }
  }

  /// The project as the config has it now, or null after telling the user why
  /// nginx cannot be set up: another window removed or linked it meanwhile.
  Future<ProjectInfo?> _entryForSetup(
      OdooProjectsNotifier notifier, ProjectInfo proj) async {
    try {
      await notifier.reload();
    } catch (e) {
      debugPrint('[OdooProjectsScreen] reload failed for ${proj.path}: $e');
      if (mounted) _showError(context.l10n.nginxFailed(e.toString()));
      return null;
    }
    final entry = notifier.listed(proj.path);
    if (entry == null) {
      if (mounted) context.showSaveProblem(PatchResult.missing);
      return null;
    }
    if (entry.hasNginx && entry.nginxSubdomain != proj.nginxSubdomain) {
      if (mounted) {
        _showError(context.l10n.nginxAlreadyLinked(entry.nginxSubdomain!));
      }
      return null;
    }
    return entry;
  }

  Future<void> _setupNginx(ProjectInfo proj) async {
    // Read before any await: switching tabs disposes this screen, and `ref`
    // must not be used after that, yet the project still has to be saved.
    final notifier = ref.read(odooProjectsProvider.notifier);
    final nginx = await NginxService.loadSettings();
    final suffix = (nginx['domainSuffix'] ?? '').toString();
    if (suffix.isEmpty || (nginx['confDir'] ?? '').toString().isEmpty) {
      HomeScreen.navigateToSettings(settingsTab: 4);
      return;
    }

    final confDir = (nginx['confDir'] ?? '').toString();
    final existingSubs =
        await NginxService.getExistingSubdomains(confDir, suffix);
    final usedPorts = await NginxService.getUsedPorts();

    if (!mounted) return;
    final result = await AppDialog.show<NginxSetupResult>(
      context: context,
      builder: (ctx) => NginxSetupDialog(
        initialSubdomain: NginxService.sanitizeSubdomain(proj.name),
        domainSuffix: suffix,
        existingSubdomains: existingSubs,
        usedPorts: usedPorts,
      ),
    );
    if (result == null) return;
    final entry = await _entryForSetup(notifier, proj);
    if (entry == null) return;
    proj = entry;

    if (result.isLink) {
      try {
        final dotSuffix = suffix.startsWith('.') ? suffix : '.$suffix';
        // Read ports from nginx conf and update project + odoo.conf
        final ports = await NginxService.parseOdooPorts(
            confDir, result.subdomain, suffix);
        var updated = proj.copyWith(nginxSubdomain: () => result.subdomain);
        if (ports.httpPort != null && ports.lpPort != null) {
          updated = updated.copyWith(
            httpPort: ports.httpPort,
            longpollingPort: ports.lpPort,
          );
          await _updateOdooConf(
            updated,
            httpChanged: updated.httpPort != proj.httpPort,
            lpChanged: updated.longpollingPort != proj.longpollingPort,
          );
        }
        final saved = await notifier.updateProject(proj, updated);
        if (mounted && !context.showSaveProblem(saved)) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(context.l10n.nginxLinked('${result.subdomain}$dotSuffix'))),
          );
        }
      } catch (e) {
        debugPrint('[OdooProjectsScreen] nginx link failed for ${proj.path}: $e');
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(context.l10n.nginxFailed(e.toString())),
              backgroundColor: Colors.red,
            ),
          );
        }
      }
      return;
    }

    try {
      final (:domain, :warning) = await NginxService.setupOdoo(
        subdomain: result.subdomain,
        httpPort: proj.httpPort,
        longpollingPort: proj.longpollingPort,
      );
      final updated = proj.copyWith(nginxSubdomain: () => result.subdomain);
      final saved = await notifier.updateProject(proj, updated);
      if (!mounted ||
          context.showSaveProblem(saved,
              nginxDomain: domain, warning: warning)) {
        return;
      }
      if (warning != null) {
        _showError(context.l10n.nginxNotFullyApplied(warning));
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.l10n.nginxSetupSuccess(domain))),
        );
      }
    } catch (e) {
      debugPrint('[OdooProjectsScreen] nginx setup failed for ${proj.path}: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(context.l10n.nginxFailed(e.toString())),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  Future<void> _removeNginx(ProjectInfo proj) async {
    final notifier = ref.read(odooProjectsProvider.notifier); // see _setupNginx
    final subdomain = NginxService.sanitizeSubdomain(proj.name);
    final confirmed = await AppDialog.show<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            Text(context.l10n.nginxRemove),
            const Spacer(),
            AppDialog.closeButton(ctx, onClose: () => Navigator.pop(ctx, false)),
          ],
        ),
        content: Text(context.l10n.nginxConfirmRemove(proj.name)),
        actions: [
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: FilledButton.styleFrom(backgroundColor: Colors.red),
              child: Text(context.l10n.nginxRemove)),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      final nginx = await NginxService.loadSettings();
      final suffix = (nginx['domainSuffix'] ?? '').toString();
      final dotSuffix = suffix.startsWith('.') ? suffix : '.$suffix';
      // Another window may have linked another subdomain or removed it meanwhile.
      await notifier.reload();
      final entry = notifier.listed(proj.path);
      if (entry == null) {
        if (mounted) context.showSaveProblem(PatchResult.missing);
        return;
      }
      final sub = entry.nginxSubdomain ?? proj.nginxSubdomain ?? subdomain;
      final removal =
          entry.hasNginx ? await NginxService.removeNginx(sub) : null;
      // Clear subdomain from project. Nothing to report when the project is gone
      // by now: its nginx is removed either way.
      await notifier.updateProject(
          entry, entry.copyWith(nginxSubdomain: () => null));
      if (mounted) context.showNginxRemoval('$sub$dotSuffix', removal);
    } catch (e) {
      debugPrint('[OdooProjectsScreen] nginx removal failed for ${proj.path}: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(context.l10n.nginxFailed(e.toString())),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  Future<void> _toggleFavourite(ProjectInfo proj) async {
    final saved =
        await ref.read(odooProjectsProvider.notifier).toggleFavourite(proj);
    if (mounted) context.showSaveProblem(saved);
  }

  Future<void> _remove(ProjectInfo project) async {
    final notifier = ref.read(odooProjectsProvider.notifier); // see _setupNginx
    final servers = ref.read(runningServersProvider.notifier);
    bool deleteFiles = false;

    final confirmed = await AppDialog.show<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Row(
            children: [
              Text(context.l10n.deleteProjectTitle),
              const Spacer(),
              AppDialog.closeButton(ctx, onClose: () => Navigator.pop(ctx, false)),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(context.l10n.deleteProjectConfirm(project.name)),
              const SizedBox(height: AppSpacing.xs),
              Text(project.path,
                  style: TextStyle(
                      fontFamily: 'monospace',
                      fontSize: AppFontSize.sm,
                      color: Colors.grey.shade500)),
              const SizedBox(height: AppSpacing.lg),
              Row(
                children: [
                  Checkbox(
                    value: deleteFiles,
                    onChanged: (v) =>
                        setDialogState(() => deleteFiles = v ?? false),
                  ),
                  Expanded(
                    child: Text(
                      context.l10n.alsoDeleteFromDisk,
                      style: const TextStyle(color: Colors.red),
                    ),
                  ),
                ],
              ),
            ],
          ),
          actions: [
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                style: FilledButton.styleFrom(backgroundColor: Colors.red),
                child: Text(context.l10n.delete)),
          ],
        ),
      ),
    );

    if (confirmed == true) {
      // Nothing in the app could stop it once the project is gone.
      await servers.stop(project.path);
      if (deleteFiles) {
        try {
          final dir = Directory(project.path);
          if (await dir.exists()) {
            await dir.delete(recursive: true);
          }
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(context.l10n.deletedPath(project.path))),
            );
          }
        } catch (e) {
          debugPrint(
              '[OdooProjectsScreen] delete ${project.path} failed: $e');
          if (mounted) _showError(context.l10n.failedToDelete(e.toString()));
          // Stays listed, so the user can still find what is left.
          return;
        }
      }
      final (:nginx, :error) = await notifier.deleteProject(project);
      if (!mounted) return;
      if (error != null) _showError(context.l10n.nginxFailed(error));
      if (nginx?.warning != null || nginx?.keptAs != null) {
        context.showNginxRemoval(nginx!.domain, nginx);
      }
    }
  }

  // ── List View ──

  Widget _buildListView(List<ProjectInfo> filtered) {
    return OdooProjectListView(
      projects: filtered,
      onToggleFavourite: _toggleFavourite,
      onShowInfo: _showProjectInfo,
      onOpenWorkspace: _openWorkspaceView,
      onGitPull: _runGitPull,
      onGitCommit: _runGitCommit,
      onOpenInVscode: (proj) => _openInVscode(proj.path),
      onRemove: _remove,
    );
  }

  // ── Grid View ──

  Widget _buildGridView(List<ProjectInfo> filtered) {
    return OdooProjectGridView(
      projects: filtered,
      selectedPath: _selectedPath,
      onToggleFavourite: _toggleFavourite,
      onShowInfo: _showProjectInfo,
      onOpenWorkspace: _openWorkspaceView,
      onGitPull: _runGitPull,
      onGitCommit: _runGitCommit,
      onSelectivePull: _runSelectivePull,
      onSelect: (proj) => setState(() => _selectedPath = _selectedPath == proj.path ? null : proj.path),
      onOpenInVscode: (proj) => _openInVscode(proj.path),
      onOpenInFileManager: (proj) => _openInFileManager(proj.path),
      onOpenInTerminal: (proj) => _openInTerminal(proj.path),
      onOpenInBrowser: _openInBrowser,
      onRemove: _remove,
    );
  }

  void _showProjectInfo(ProjectInfo proj) async {
    final nginx = await NginxService.loadSettings();
    final suffix = (nginx['domainSuffix'] ?? '').toString();
    final dotSuffix = suffix.startsWith('.') ? suffix : '.$suffix';
    final domain = proj.hasNginx
        ? await NginxService.siteDomain(proj.nginxSubdomain!)
        : null;

    if (!mounted) return;
    // The dialog stays open after a save, so every later action must start from
    // the last values, not from the ones the dialog was opened with. [current] is
    // what the dialog shows, [saved] what the config got: after a failed save they
    // differ, and the next save must still send the difference.
    var current = proj;
    var saved = proj;
    // Port changes not fully applied yet: the next save retries them even when
    // it does not change the ports again.
    var httpPending = false;
    var lpPending = false;
    // Also those left from before this dialog was opened. The dialog does not
    // wait for the files; a save reads them again.
    var mismatches = const <PortMismatch>[];
    var saves = 0; // only the newest one may set [mismatches]
    VoidCallback? refreshDialog;
    unawaited(ProjectPorts.mismatches(proj).then((found) {
      if (saves > 0) return;
      mismatches = found;
      refreshDialog?.call();
    }));
    final notifier = ref.read(odooProjectsProvider.notifier);
    final l10n = context.l10n;
    Future<PatchResult> save(ProjectInfo next) async {
      final result = await notifier.updateProject(saved, next);
      if (result == PatchResult.patched) saved = next;
      return result;
    }

    AppDialog.show(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          refreshDialog = () {
            if (ctx.mounted) setDialogState(() {});
          };
          return ProjectInfoDialog(
          project: current,
          domain: domain,
          domainSuffix: dotSuffix,
          portMismatches: mismatches,
          onDbChanged: (dbName) async {
            current = current.copyWith(dbName: () => dbName);
            final result = await save(current);
            if (mounted) context.showSaveProblem(result);
          },
          onSaved: (updated) async {
            final old = current;
            final next = updated.copyWith(
              nginxSubdomain: old.nginxSubdomain != null
                  ? () => old.nginxSubdomain
                  : null,
              favourite: old.favourite,
              dbName: old.dbName != null ? () => old.dbName : null,
            );
            current = next;
            try {
              final problem = (await save(next)).problem(l10n);
              if (problem != null) throw NotSavedException(problem);
            } catch (e) {
              if (identical(current, next)) {
                current = old;
              } else {
                // The database was changed meanwhile, on top of [next].
                httpPending |= old.httpPort != next.httpPort;
                lpPending |= old.longpollingPort != next.longpollingPort;
              }
              debugPrint('[OdooProjectsScreen] saving ${old.path} failed: $e');
              if (mounted) _showError(e.toString());
              rethrow;
            }

            final thisSave = ++saves;
            var found = await ProjectPorts.mismatches(next);
            final httpChanged = httpPending ||
                old.httpPort != next.httpPort ||
                found.any((m) => m.http != null);
            final lpChanged = lpPending ||
                old.longpollingPort != next.longpollingPort ||
                found.any((m) => m.longpolling != null);
            if (httpChanged || lpChanged) {
              httpPending = lpPending = false;
              // Another window may have changed the nginx link meanwhile; the
              // save has just reloaded the list.
              final entry = notifier.listed(next.path);
              // Its other port may be newer than the one shown here, too.
              final applied = entry ?? next;
              final taken = await _updateOdooConf(applied,
                  httpChanged: httpChanged, lpChanged: lpChanged);
              final confOk = (taken.http || !httpChanged) &&
                  (taken.longpolling || !lpChanged);
              var nginxOk = true;
              if (entry != null && entry.hasNginx) {
                final ports = await ProjectPorts.forNginx(applied,
                    taken: taken,
                    changed: (http: httpChanged, longpolling: lpChanged));
                if (ports != null) {
                  nginxOk = await _updateNginxConf(
                      entry.nginxSubdomain!, ports.http, ports.longpolling);
                }
              }
              if (!confOk || !nginxOk) {
                httpPending |= httpChanged;
                lpPending |= lpChanged;
              }
              found = await ProjectPorts.mismatches(applied);
            }
            if (thisSave == saves) mismatches = found;
            if (ctx.mounted) setDialogState(() {});
          },
          onNginxSetup: (_) async {
            Navigator.pop(ctx);
            await _setupNginx(saved);
          },
          onNginxRemove: (_) async {
            Navigator.pop(ctx);
            await _removeNginx(saved);
          },
          );
        },
      ),
    );
  }

  // ── Build ──

  @override
  Widget build(BuildContext context) {
    final asyncState = ref.watch(odooProjectsProvider);
    final isGridView = asyncState.valueOrNull?.gridView ?? true;

    return Padding(
      padding: AppSpacing.screenPadding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.folder_special, size: AppIconSize.xl),
              const SizedBox(width: AppSpacing.md),
              Text(context.l10n.projectsTitle,
                  style: Theme.of(context).textTheme.headlineSmall),
              const Spacer(),
              IconButton(
                onPressed: () {
                  ref.read(odooProjectsProvider.notifier).toggleGridView();
                },
                icon: Icon(isGridView ? Icons.view_list : Icons.grid_view),
                tooltip: isGridView
                    ? context.l10n.wsViewList
                    : context.l10n.wsViewGrid,
              ),
              FilledButton.icon(
                onPressed: _quickCreate,
                icon: const Icon(Icons.rocket_launch),
                label: Text(context.l10n.create),
              ),
              const SizedBox(width: AppSpacing.sm),
              FilledButton.tonalIcon(
                onPressed: _importProject,
                icon: const Icon(Icons.download),
                label: Text(context.l10n.import_),
              ),
              const SizedBox(width: AppSpacing.sm),
              IconButton.filled(
                onPressed: () =>
                    ref.read(odooProjectsProvider.notifier).reload(),
                icon: const Icon(Icons.refresh),
                tooltip: context.l10n.refresh,
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            context.l10n.projectsSubtitle,
            style: Theme.of(context)
                .textTheme
                .bodyMedium
                ?.copyWith(color: Colors.grey),
          ),
          const SizedBox(height: AppSpacing.lg),
          // Search bar + favourites-only filter
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _searchController,
                  decoration: InputDecoration(
                    hintText: context.l10n.projectsSearchHint,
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
              const SizedBox(width: AppSpacing.sm),
              IconButton(
                onPressed: () => _setFavouritesOnly(!_favouritesOnly),
                icon: Icon(
                  _favouritesOnly ? Icons.star : Icons.star_border,
                  color: _favouritesOnly ? Colors.amber : null,
                ),
                tooltip: context.l10n.showFavouritesOnly,
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.lg),
          asyncState.when(
            loading: () => const Expanded(
                child: Center(child: CircularProgressIndicator())),
            error: (err, _) => Expanded(
              child: Center(child: Text(err.toString())),
            ),
            data: (state) {
              final projects = state.projects;
              final filtered = _applyFilter(projects);
              if (projects.isEmpty) {
                return Expanded(
                  child: Center(child: Text(context.l10n.projectsEmpty)),
                );
              }
              if (filtered.isEmpty) {
                return Expanded(
                  child: Center(child: Text(context.l10n.projectsNoMatch)),
                );
              }
              return Expanded(
                child: isGridView
                    ? _buildGridView(filtered)
                    : _buildListView(filtered),
              );
            },
          ),
        ],
      ),
    );
  }
}
