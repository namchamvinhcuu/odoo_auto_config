import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:odoo_auto_config/constants/app_constants.dart';
import 'package:odoo_auto_config/l10n/app_localizations.dart';
import 'package:odoo_auto_config/l10n/l10n_extension.dart';
import 'package:odoo_auto_config/models/folder_structure_config.dart';
import 'package:odoo_auto_config/models/json_values.dart';
import 'package:odoo_auto_config/models/profile.dart';
import 'package:odoo_auto_config/models/project_info.dart';
import 'package:odoo_auto_config/providers/odoo_projects_provider.dart';
import 'package:odoo_auto_config/services/folder_structure_service.dart';
import 'package:odoo_auto_config/services/git_token_service.dart';
import 'package:odoo_auto_config/services/new_folder.dart';
import 'package:odoo_auto_config/services/nginx_service.dart';
import 'package:odoo_auto_config/services/odoo_conf_service.dart';
import 'package:odoo_auto_config/services/platform_service.dart';
import 'package:odoo_auto_config/services/storage_service.dart';
import 'package:odoo_auto_config/templates/odoo_templates.dart';
import 'package:odoo_auto_config/widgets/directory_picker_field.dart';
import 'package:odoo_auto_config/widgets/log_output.dart';
import 'package:odoo_auto_config/widgets/nginx_setup_dialog.dart';
import 'package:odoo_auto_config/widgets/save_problem.dart';

class QuickCreateDialog extends ConsumerStatefulWidget {
  const QuickCreateDialog({super.key});

  @override
  ConsumerState<QuickCreateDialog> createState() => _QuickCreateDialogState();
}

class _QuickCreateDialogState extends ConsumerState<QuickCreateDialog> {
  final _folderService = FolderStructureService();
  final _projectNameController = TextEditingController();
  final _httpPortController = TextEditingController();
  final _longpollingPortController = TextEditingController();
  final _gitOrgController = TextEditingController();
  final _logs = <String>[];

  List<Profile> _profiles = [];
  Profile? _selectedProfile;
  String _baseDir = '';
  bool _loading = true;
  bool _creating = false;
  bool _done = false;
  String? _portError;
  ProjectInfo? _createdProject;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    setState(() => _loading = true);
    final List<Map<String, dynamic>> profilesJson;
    final List<Map<String, dynamic>> projectsJson;
    try {
      profilesJson = await StorageService.loadProfiles();
      projectsJson = await StorageService.loadProjects();
    } catch (e) {
      debugPrint('[QuickCreateDialog] cannot load the config: $e');
      if (!mounted) return;
      setState(() {
        _logs.add('[ERROR] $e');
        _loading = false;
      });
      return;
    }
    if (!mounted) return;
    // Find max port across all projects
    int maxPort = 8068;
    for (final pr in projectsJson) {
      final hp = intOf(pr['httpPort']) ?? 0;
      final lp = intOf(pr['longpollingPort']) ?? 0;
      if (hp > maxPort) maxPort = hp;
      if (lp > maxPort) maxPort = lp;
    }

    // Next pair: max+1 / max+2 (default 8069/8070)
    final nextHttp = maxPort + 1;
    final nextLp = maxPort + 2;

    setState(() {
      _profiles = profilesJson.map((j) => Profile.fromJson(j)).toList();
      if (_profiles.isNotEmpty) _selectedProfile = _profiles.first;
      _httpPortController.text = '$nextHttp';
      _longpollingPortController.text = '$nextLp';
      _loading = false;
    });
  }

  Future<void> _validatePorts() async {
    final httpPort = int.tryParse(_httpPortController.text) ?? 0;
    final lpPort = int.tryParse(_longpollingPortController.text) ?? 0;

    if (httpPort == lpPort) {
      setState(
          () => _portError = context.l10n.portsMustBeDifferent);
      return;
    }

    final conflict =
        await StorageService.checkPortConflict(httpPort, lpPort, null);
    if (!mounted) return;
    setState(() => _portError = conflict);
  }

  Future<void> _create() async {
    final profile = _selectedProfile;
    final projectName = _projectNameController.text.trim();
    if (profile == null || _baseDir.isEmpty || projectName.isEmpty) return;
    if (!NewFolder.isValidName(projectName)) {
      setState(() => _logs.add('[ERROR] ${context.l10n.folderNameInvalid}'));
      return;
    }

    final httpPort = int.tryParse(_httpPortController.text) ?? 8069;
    final lpPort = int.tryParse(_longpollingPortController.text) ?? 8072;

    final conflict =
        await StorageService.checkPortConflict(httpPort, lpPort, null);
    if (!mounted) return;
    if (conflict != null) {
      setState(() {
        _portError = conflict;
        _logs.add('[ERROR] $conflict');
      });
      return;
    }

    // Before anything is written: a listed folder is a project of the user.
    // A typed base folder may hold doubled separators.
    final projectPath = p.joinAll(p.split(p.join(_baseDir, projectName)));
    final listed = await _isListed(projectPath);

    // A second click got here first: two runs must not share one folder.
    if (!mounted || _creating) return;
    if (listed) {
      setState(() => _logs.add('[ERROR] ${context.l10n.entryPathTaken}'));
      return;
    }
    final notifier = ref.read(odooProjectsProvider.notifier);
    final l10n = context.l10n;
    setState(() {
      _creating = true;
      _portError = null;
      _logs.clear();
      _logs.add(
          '[+] Creating project "$projectName" with profile "${profile.name}"...');
    });
    context.setDialogRunning(true);

    NewFolder? folder;
    try {
      folder = await NewFolder.claim(projectPath);
      final folderConfig = FolderStructureConfig(
        baseDirectory: _baseDir,
        projectName: projectName,
        odooSourcePath: profile.odooSourcePath,
        odooVersion: profile.odooVersion,
        createAddons: profile.createAddons,
        createThirdPartyAddons: profile.createThirdPartyAddons,
        createConfigDir: false,
        createVenvDir: false,
      );
      final folderLogs = await _folderService.generate(folderConfig);
      setState(() => _logs.addAll(folderLogs));

      final confPath = p.join(projectPath, 'odoo.conf');
      final filestorePath = p.join(projectPath, 'filestore');
      await StorageService.writePrivateFile(
        confPath,
        OdooTemplates.odooConf(
          httpPort: httpPort,
          longpollingPort: lpPort,
          projectPath: projectPath,
          filestorePath: filestorePath,
          odooVersion: profile.odooVersion,
          dbHost: profile.dbHost,
          dbPort: profile.dbPort,
          dbUser: profile.dbUser,
          dbPassword: profile.dbPassword,
          dbSslmode: profile.dbSslmode,
        ),
      );
      setState(() => _logs.add('[+] Written: $confPath'));

      final vscodePath = p.join(projectPath, '.vscode');
      await Directory(vscodePath).create(recursive: true);
      setState(() => _logs.add('[+] Created: $vscodePath'));

      final launchConfig = {
        'name': 'Debug ${profile.name}',
        'type': 'debugpy',
        'request': 'launch',
        'python': PlatformService.venvPython(profile.venvPath),
        'program': profile.odooBinPath,
        'args': [
          '-c',
          '\${workspaceFolder}/odoo.conf',
          '--dev',
          'xml',
        ],
        'env': <String, dynamic>{},
        'console': 'integratedTerminal',
        'justMyCode': false,
      };

      final launch = {
        'version': '0.2.0',
        'configurations': [launchConfig],
      };

      final launchPath = p.join(vscodePath, 'launch.json');
      await File(launchPath).writeAsString(
        const JsonEncoder.withIndent('  ').convert(launch),
      );
      setState(() => _logs.add('[+] Written: $launchPath'));

      final settingsPath = p.join(vscodePath, 'settings.json');
      await File(settingsPath).writeAsString(OdooTemplates.vscodeSettings());
      setState(() => _logs.add('[+] Written: $settingsPath'));

      final readmePath = p.join(projectPath, 'README.md');
      await File(readmePath).writeAsString(
        OdooTemplates.readme(
          projectName: projectName,
          odooVersion: profile.odooVersion,
          httpPort: httpPort,
        ),
      );
      setState(() => _logs.add('[+] Written: $readmePath'));

      // Create git-repositories script (platform-specific)
      final gitOrg = _gitOrgController.text.trim();
      if (Platform.isWindows) {
        final scriptPath = p.join(projectPath, 'git-repositories.ps1');
        await File(scriptPath)
            .writeAsString(OdooTemplates.gitRepositoriesPs1(org: gitOrg));
        setState(() => _logs.add('[+] Written: $scriptPath'));
      } else {
        final scriptPath = p.join(projectPath, 'git-repositories.sh');
        await File(scriptPath)
            .writeAsString(OdooTemplates.gitRepositoriesSh(org: gitOrg));
        await Process.run('chmod', ['+x', scriptPath], runInShell: true);
        setState(() => _logs.add('[+] Written: $scriptPath'));
      }
      // The script reads GITHUB_TOKEN from this file; the app never writes it.
      if (!File(GitTokenService.envFilePath).existsSync()) {
        setState(() => _logs.add(
            '[!] ${GitTokenService.envFilePath} not found - create it with '
            'GITHUB_TOKEN=<token> so git-repositories can access GitHub'));
      }

      // Create empty ignore_repos.txt
      final ignorePath = p.join(projectPath, 'ignore_repos.txt');
      await File(ignorePath).writeAsString('');
      setState(() => _logs.add('[+] Written: $ignorePath'));

      final projectInfo = ProjectInfo(
        name: projectName,
        path: projectPath,
        description: profile.name,
        httpPort: httpPort,
        longpollingPort: lpPort,
        createdAt: DateTime.now().toIso8601String(),
      );
      final problem = (await notifier.addProject(projectInfo)).problem(l10n);
      if (problem != null) throw NotSavedException(problem);

      setState(() {
        _logs.add('');
        _logs.add('[+] Project created and saved!');
        _logs.add('[+] Path: $projectPath');
        _logs.add('[+] HTTP: $httpPort | Longpolling: $lpPort');
        _createdProject = projectInfo;
        _done = true;
      });
    } on SymlinkPermissionException catch (e) {
      if (mounted) {
        setState(() {
          _logs.add('[ERROR] $e');
          _creating = false;
        });
        context.setDialogRunning(false);
        _showSymlinkErrorDialog(e.message);
      }
      return;
    } on FolderTakenException catch (e) {
      if (mounted) {
        setState(() {
          _logs.add('[ERROR] ${l10n.folderTaken(e.path)}');
          _logs.add(l10n.folderTakenUse(l10n.import_));
        });
      }
    } catch (e) {
      debugPrint('[QuickCreateDialog] create $projectPath failed: $e');
      if (mounted) setState(() => _logs.add('[ERROR] $e'));
      if (folder != null) await _undoCreate(folder, l10n);
    } finally {
      if (mounted) {
        setState(() => _creating = false);
        context.setDialogRunning(false);
      }
    }
  }

  static Future<bool> _isListed(String path) async =>
      (await StorageService.loadProjects()).any((entry) {
        final listed = (entry['path'] ?? '').toString();
        return listed.isNotEmpty && p.equals(listed, path);
      });

  /// Without this a retry would be refused. A listed folder stays: the save went
  /// through before the error, or another window added it meanwhile.
  Future<void> _undoCreate(NewFolder folder, AppLocalizations l10n) async {
    String line;
    try {
      if (await _isListed(folder.path)) return;
      // An unreadable config loads as an empty list, which says nothing.
      if (StorageService.isConfigUnreadable) {
        line = '[WARN] ${l10n.folderKept(folder.path)}';
      } else {
        await folder.undo();
        line = '[=] Rolled back: ${folder.path}';
      }
    } catch (e) {
      debugPrint('[QuickCreateDialog] undo ${folder.path} failed: $e');
      line = '[WARN] Could not remove ${folder.path}: $e';
    }
    if (mounted) setState(() => _logs.add(line));
  }

  Future<void> _setupNginx() async {
    final proj = _createdProject;
    if (proj == null) return;
    final notifier = ref.read(odooProjectsProvider.notifier);
    final l10n = context.l10n;

    final nginx = await NginxService.loadSettings();
    final suffix = (nginx['domainSuffix'] ?? '').toString();
    if (suffix.isEmpty || (nginx['confDir'] ?? '').toString().isEmpty) {
      if (mounted) {
        setState(() {
          _logs.add(
            '\x1B[0;31m[-] Nginx not configured. Go to Settings > Nginx first.\x1B[0m',
          );
        });
      }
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
    if (result == null || !mounted) return;

    // Closing the dialog now would hide the result.
    context.setDialogRunning(true);
    try {
      if (result.isLink) {
        // Link existing conf — just update the subdomain, no new conf created
        final dotSuffix = suffix.startsWith('.') ? suffix : '.$suffix';
        final ports = await NginxService.parseOdooPorts(
            confDir, result.subdomain, suffix);
        var updated = proj.copyWith(nginxSubdomain: () => result.subdomain);
        if (ports.httpPort != null && ports.lpPort != null) {
          updated = updated.copyWith(
            httpPort: ports.httpPort,
            longpollingPort: ports.lpPort,
          );
          // The odoo.conf just generated still has the ports typed in the form.
          try {
            await OdooConfService.updatePorts(
              proj.path,
              httpPort: ports.httpPort!,
              longpollingPort: ports.lpPort!,
            );
          } catch (e) {
            debugPrint('[QuickCreateDialog] odoo.conf update failed for ${proj.path}: $e');
            if (mounted) {
              setState(() => _logs.add(
                  '\x1B[0;31m[-] ${context.l10n.odooConfUpdateFailed(e.toString())}\x1B[0m'));
            }
          }
        }
        final problem =
            (await notifier.updateProject(proj, updated)).problem(l10n);
        if (problem != null) throw NotSavedException(problem);
        if (mounted) {
          setState(() {
            _createdProject = updated;
            _logs.add('\x1B[0;32m[+] Nginx linked: ${result.subdomain}$dotSuffix\x1B[0m');
          });
        }
        return;
      }

      final (:domain, :warning) = await NginxService.setupOdoo(
        subdomain: result.subdomain,
        httpPort: proj.httpPort,
        longpollingPort: proj.longpollingPort,
      );
      final updated = proj.copyWith(nginxSubdomain: () => result.subdomain);
      final problem = (await notifier.updateProject(proj, updated))
          .problem(l10n, nginxDomain: domain, warning: warning);
      if (problem != null) throw NotSavedException(problem);
      if (mounted) {
        setState(() {
          _createdProject = updated;
          _logs.add('\x1B[0;32m[+] Nginx setup: $domain\x1B[0m');
          if (warning != null) {
            _logs.add('\x1B[0;31m[-] ${context.l10n.nginxNotFullyApplied(warning)}\x1B[0m');
          }
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _logs.add('\x1B[0;31m[-] Nginx failed: $e\x1B[0m');
        });
      }
    } finally {
      if (mounted) context.setDialogRunning(false);
    }
  }

  void _showSymlinkErrorDialog(String message) {
    AppDialog.show(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            Icon(Icons.warning_amber, color: Colors.orange, size: AppIconSize.lg),
            const SizedBox(width: AppSpacing.sm),
            Text(context.l10n.symlinkErrorTitle),
            const Spacer(),
            AppDialog.closeButton(ctx),
          ],
        ),
        content: SizedBox(
          width: AppDialog.widthSm,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(context.l10n.symlinkErrorDesc),
              const SizedBox(height: AppSpacing.lg),
              Card(
                color: Colors.orange.withValues(alpha: 0.1),
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(context.l10n.symlinkErrorSteps,
                          style: const TextStyle(fontWeight: FontWeight.bold)),
                      const SizedBox(height: AppSpacing.sm),
                      Text(context.l10n.symlinkErrorStep1),
                      Text(context.l10n.symlinkErrorStep2),
                      Text(context.l10n.symlinkErrorStep3),
                      Text(context.l10n.symlinkErrorStep4),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              Text(context.l10n.symlinkErrorRetry,
                  style: TextStyle(color: Colors.grey.shade600, fontSize: AppFontSize.sm)),
            ],
          ),
        ),
      ),
    );
  }

  bool get _canCreate =>
      !_creating &&
      _selectedProfile != null &&
      _baseDir.isNotEmpty &&
      _projectNameController.text.trim().isNotEmpty &&
      _portError == null;

  @override
  void dispose() {
    _projectNameController.dispose();
    _httpPortController.dispose();
    _longpollingPortController.dispose();
    _gitOrgController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: AppDialog.widthLg, maxHeight: AppDialog.heightXl),
        child: Padding(
          padding: AppSpacing.screenPadding,
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.rocket_launch, size: AppIconSize.lg),
                        const SizedBox(width: AppSpacing.sm),
                        Text(context.l10n.quickCreateTitle,
                            style: Theme.of(context).textTheme.titleLarge),
                        const Spacer(),
                        AppDialog.closeButton(context, onClose: () => Navigator.pop(context, _done)),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.lg),

                    if (_profiles.isEmpty)
                      Padding(
                        padding: AppSpacing.cardPadding,
                        child: Text(
                            context.l10n.noProfilesFound),
                      )
                    else ...[
                      // Profile
                      DropdownButtonFormField<Profile>(
                        isExpanded: true,
                        initialValue: _selectedProfile,
                        decoration: InputDecoration(
                          labelText: context.l10n.profile,
                          border: const OutlineInputBorder(),
                          isDense: true,
                        ),
                        items: _profiles
                            .map((pr) => DropdownMenuItem(
                                  value: pr,
                                  child: Text(
                                      '${pr.name}  (Odoo ${pr.odooVersion})'),
                                ))
                            .toList(),
                        onChanged: (v) =>
                            setState(() => _selectedProfile = v),
                      ),
                      const SizedBox(height: AppSpacing.md),

                      // Base directory
                      DirectoryPickerField(
                        label: context.l10n.baseDirectory,
                        value: _baseDir,
                        onChanged: (v) => setState(() => _baseDir = v),
                      ),
                      const SizedBox(height: AppSpacing.md),

                      // Project name
                      TextField(
                        controller: _projectNameController,
                        decoration: InputDecoration(
                          labelText: context.l10n.projectName,
                          hintText: context.l10n.projectNameHint,
                          border: const OutlineInputBorder(),
                          isDense: true,
                        ),
                        onChanged: (_) => setState(() {}),
                      ),
                      const SizedBox(height: AppSpacing.md),

                      // Ports
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _httpPortController,
                              decoration: InputDecoration(
                                labelText: context.l10n.httpPort,
                                border: const OutlineInputBorder(),
                                isDense: true,
                              ),
                              keyboardType: TextInputType.number,
                              onChanged: (_) => _validatePorts(),
                            ),
                          ),
                          const SizedBox(width: AppSpacing.md),
                          Expanded(
                            child: TextField(
                              controller: _longpollingPortController,
                              decoration: InputDecoration(
                                labelText: context.l10n.longpollingPort,
                                border: const OutlineInputBorder(),
                                isDense: true,
                              ),
                              keyboardType: TextInputType.number,
                              onChanged: (_) => _validatePorts(),
                            ),
                          ),
                        ],
                      ),

                      if (_portError != null) ...[
                        const SizedBox(height: AppSpacing.sm),
                        Text(_portError!,
                            style: const TextStyle(
                                color: Colors.red, fontSize: AppFontSize.sm)),
                      ],
                      const SizedBox(height: AppSpacing.md),

                      // Organization (token comes from ~/.secrets/github.env)
                      TextField(
                        controller: _gitOrgController,
                        decoration: InputDecoration(
                          labelText: context.l10n.gitOrg,
                          hintText: context.l10n.gitOrgHint,
                          border: const OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.md),

                      // Create button
                      Row(
                        children: [
                          FilledButton.icon(
                            onPressed: _canCreate ? _create : null,
                            icon: _creating
                                ? const SizedBox(
                                    width: AppIconSize.md,
                                    height: AppIconSize.md,
                                    child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.white),
                                  )
                                : const Icon(Icons.rocket_launch),
                            label: Text(_creating
                                ? context.l10n.creating
                                : context.l10n.createProject),
                          ),
                          if (_done) ...[
                            const SizedBox(width: AppSpacing.md),
                            const Icon(Icons.check_circle,
                                color: Colors.green),
                            const SizedBox(width: AppSpacing.xs),
                            Text(context.l10n.done,
                                style: const TextStyle(color: Colors.green)),
                            if (_createdProject != null &&
                                !_createdProject!.hasNginx) ...[
                              const SizedBox(width: AppSpacing.lg),
                              FilledButton.tonalIcon(
                                onPressed: _setupNginx,
                                icon: const Icon(Icons.dns),
                                label: Text(context.l10n.setupNginx),
                              ),
                            ],
                          ],
                        ],
                      ),
                    ],
                    const SizedBox(height: AppSpacing.md),

                    // Log output
                    Flexible(child: LogOutput(lines: _logs, height: AppDialog.logHeightSm)),
                  ],
                ),
        ),
      ),
    );
  }
}
