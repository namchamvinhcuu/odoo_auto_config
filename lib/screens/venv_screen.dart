import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:odoo_auto_config/constants/app_constants.dart';
import 'package:odoo_auto_config/models/python_info.dart';
import 'package:odoo_auto_config/models/venv_config.dart';
import 'package:odoo_auto_config/models/venv_info.dart';
import 'package:odoo_auto_config/providers/venv_provider.dart';
import 'package:odoo_auto_config/services/new_folder.dart';
import 'package:odoo_auto_config/services/platform_service.dart';
import 'package:odoo_auto_config/services/python_checker_service.dart';
import 'package:odoo_auto_config/services/venv_service.dart';
import 'package:odoo_auto_config/widgets/directory_picker_field.dart';
import 'package:odoo_auto_config/widgets/log_output.dart';
import 'package:odoo_auto_config/widgets/save_problem.dart';
import 'package:odoo_auto_config/widgets/status_card.dart';
import 'package:odoo_auto_config/l10n/l10n_extension.dart';
import 'venv/install_requirements_dialog.dart';
import 'venv/package_list_dialog.dart';
import 'venv/pip_install_dialog.dart';

class VenvScreen extends ConsumerStatefulWidget {
  const VenvScreen({super.key});

  @override
  ConsumerState<VenvScreen> createState() => _VenvScreenState();
}

class _VenvScreenState extends ConsumerState<VenvScreen>
    with SingleTickerProviderStateMixin {
  final _checker = PythonCheckerService();
  final _venvService = VenvService();
  final _venvNameController = TextEditingController(text: 'venv');
  final _logs = <String>[];

  late final TabController _tabController;

  List<PythonInfo> _pythons = [];
  PythonInfo? _selectedPython;
  String _targetDir = '';
  bool _loading = false;
  bool _creating = false;

  // Scan existing venvs
  String _scanDir = '';
  List<VenvInfo> _foundVenvs = [];
  bool _scanning = false;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    _loadPythons();
  }

  Future<void> _loadPythons() async {
    if (!mounted) return;
    setState(() => _loading = true);
    try {
      final results = await _checker.detectAll();
      if (!mounted) return;
      setState(() {
        _pythons = results.where((p) => p.hasVenv).toList();
        if (_pythons.isNotEmpty) _selectedPython = _pythons.first;
      });
    } catch (e) {
      debugPrint('[VenvScreen] cannot look for Python: $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _registerVenv(VenvInfo venv, VenvNotifier notifier) async {
    await notifier.register(venv);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.l10n.registeredVenv(venv.name))),
      );
    }
  }

  Future<void> _deleteVenv(VenvInfo venv) async {
    bool deleteFiles = false;
    final notifier = ref.read(venvProvider.notifier);

    final confirmed = await AppDialog.show<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Row(
            children: [
              Text(context.l10n.deleteVenvTitle),
              const Spacer(),
              AppDialog.closeButton(ctx),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(context.l10n.deleteVenvConfirm(venv.name)),
              const SizedBox(height: AppSpacing.xs),
              Text(venv.path,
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
                      context.l10n.alsoDeleteVenvFromDisk,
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
                style: FilledButton.styleFrom(
                    backgroundColor: Colors.red),
                child: Text(context.l10n.delete)),
          ],
        ),
      ),
    );

    if (confirmed == true) {
      if (deleteFiles) {
        // Not deleted → stays listed, so the user can still find it.
        try {
          final others = await _venvService.deleteVenv(venv.path);
          if (others != null) {
            if (mounted) {
              _showError(others.isEmpty
                  ? context.l10n.venvNotDeletedNoVenv(venv.path)
                  : context.l10n.venvNotDeleted(
                      venv.path,
                      [...others.take(5), if (others.length > 5) '…']
                          .join(', ')));
            }
            return;
          }
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(context.l10n.deletedPath(venv.path))),
            );
          }
        } catch (e) {
          debugPrint('[VenvScreen] delete ${venv.path} failed: $e');
          if (mounted) _showError(context.l10n.failedToDelete(e.toString()));
          return;
        }
      }
      await notifier.remove(venv.path);
    }
  }

  Future<void> _showPackages(VenvInfo venv) async {
    await AppDialog.show(
      context: context,
      builder: (ctx) => PackageListDialog(venvPath: venv.path),
    );
  }

  Future<void> _pipInstallPackage(VenvInfo venv) async {
    await AppDialog.show(
      context: context,
      builder: (ctx) => PipInstallDialog(venvPath: venv.path, venvName: venv.name),
    );
  }

  Future<void> _installRequirements(VenvInfo venv) async {
    String? reqFile;
    if (PlatformService.isWindows) {
      reqFile = await PlatformService.pickFile(
        dialogTitle: 'Select requirements.txt',
        filter: 'Text files (*.txt)|*.txt|All files (*.*)|*.*',
      );
    } else {
      final result = await FilePicker.platform.pickFiles(
        dialogTitle: 'Select requirements.txt',
        type: FileType.any,
      );
      reqFile = result?.files.single.path;
    }
    if (reqFile == null) return;

    // Verify file exists
    if (!await File(reqFile).exists()) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(context.l10n.filePNotFound),
            backgroundColor: Colors.red,
          ),
        );
      }
      return;
    }

    if (!mounted) return;

    AppDialog.show(
      context: context,
      builder: (ctx) => InstallRequirementsDialog(
        venvPath: venv.path,
        requirementsFile: reqFile!,
        venvService: _venvService,
      ),
    );
  }

  Future<void> _renameVenv(VenvInfo venv) async {
    // Read before the dialog: a tab switch under it disposes this screen.
    final notifier = ref.read(venvProvider.notifier);
    final controller = TextEditingController(text: venv.label);
    final newLabel = await AppDialog.show<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            Text(context.l10n.renameVenv),
            const Spacer(),
            AppDialog.closeButton(ctx),
          ],
        ),
        content: TextField(
          controller: controller,
          decoration: InputDecoration(
            labelText: context.l10n.labelField,
            hintText: context.l10n.labelHint,
            border: const OutlineInputBorder(),
          ),
          autofocus: true,
          onSubmitted: (v) => Navigator.pop(ctx, v),
        ),
        actions: [
          FilledButton(
              onPressed: () => Navigator.pop(ctx, controller.text),
              child: Text(context.l10n.save)),
        ],
      ),
    );
    controller.dispose();
    if (newLabel != null) {
      final result = await notifier.rename(venv.path, newLabel);
      if (mounted) context.showSaveProblem(result);
    }
  }

  /// A tab switch disposes this screen while a venv is created or a folder is
  /// scanned: the work must still finish and register what it found.
  void _log(String line) {
    if (mounted) setState(() => _logs.add(line));
  }

  Future<void> _createVenv() async {
    final python = _selectedPython;
    if (python == null || _targetDir.isEmpty) return;
    final l10n = context.l10n;
    final notifier = ref.read(venvProvider.notifier);
    final config = VenvConfig(
      pythonPath: python.executablePath,
      targetDirectory: _targetDir,
      venvName: _venvNameController.text.trim(),
    );

    setState(() {
      _creating = true;
      _logs.clear();
    });
    try {
      if (!NewFolder.isValidName(config.venvName)) {
        _log('[ERROR] ${l10n.folderNameInvalid}');
        return;
      }
      _log('[+] Starting venv creation...');
      _log('    Python: ${config.pythonPath}');
      _log('    Target: ${config.fullPath}');

      final result = await _venvService.createVenv(config);
      if (!result.isSuccess) {
        _log('[ERROR] Failed to create virtual environment');
        // Debian explains a missing python3-venv on stdout.
        if (result.stdout.isNotEmpty) _log(result.stdout);
        if (result.stderr.isNotEmpty) _log(result.stderr);
        return;
      }
      _log('[+] Virtual environment created successfully!');
      if (result.stdout.isNotEmpty) _log(result.stdout);

      final valid = await _venvService.validateVenv(config.fullPath);
      if (valid) {
        _log('[+] Venv validated: Python executable found');
        _log('[+] Auto-registering venv...');
      } else {
        _log('[WARN] Venv created but Python executable not found');
      }
      // Auto-register after creation
      final newVenv = VenvInfo(
        path: config.fullPath,
        pythonVersion: python.version,
        pipVersion: '',
        isValid: valid,
        label: config.venvName,
      );
      await _registerVenv(newVenv, notifier);
      _log('[+] Venv registered successfully!');
    } on FolderTakenException catch (e) {
      _log('[ERROR] ${l10n.folderTaken(e.path)}');
      _log(l10n.folderTakenOtherName);
    } catch (e) {
      debugPrint('[VenvScreen] create ${config.fullPath} failed: $e');
      _log('[ERROR] $e');
    } finally {
      if (mounted) setState(() => _creating = false);
    }
  }

  Future<void> _scanForVenvs() async {
    if (_scanDir.isEmpty) return;
    final notifier = ref.read(venvProvider.notifier);
    final registeredVenvs =
        ref.read(venvProvider).valueOrNull?.registeredVenvs ?? [];

    setState(() {
      _scanning = true;
      _foundVenvs = [];
    });

    try {
      final results = await _venvService.scanForVenvs(_scanDir);
      if (mounted) setState(() => _foundVenvs = results);

      // Auto-register all found venvs
      for (final venv in results) {
        if (venv.isValid && !registeredVenvs.any((v) => v.path == venv.path)) {
          await notifier.register(venv);
        }
      }
    } catch (e) {
      debugPrint('[VenvScreen] scan $_scanDir failed: $e');
      if (mounted) _showError(context.l10n.venvScanFailed(e.toString()));
    } finally {
      if (mounted) setState(() => _scanning = false);
    }
  }

  void _showError(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), backgroundColor: Colors.red),
    );
  }

  @override
  void dispose() {
    _venvNameController.dispose();
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: AppSpacing.screenPadding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.terminal, size: AppIconSize.xl),
              const SizedBox(width: AppSpacing.md),
              Text(
                context.l10n.venvTitle,
                style: Theme.of(context).textTheme.headlineSmall,
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.lg),
          TabBar(
            controller: _tabController,
            tabs: [
              Tab(icon: const Icon(Icons.bookmark), text: context.l10n.registered),
              Tab(icon: const Icon(Icons.search), text: context.l10n.scan),
              Tab(icon: const Icon(Icons.add_circle), text: context.l10n.createNew),
            ],
          ),
          const SizedBox(height: AppSpacing.lg),
          Expanded(
            child: TabBarView(
              controller: _tabController,
              children: [
                _buildRegisteredTab(),
                _buildScanTab(),
                _buildCreateTab(),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ── Tab 1: Registered venvs ──
  Widget _buildRegisteredTab() {
    final venvAsync = ref.watch(venvProvider);
    final isLoading = venvAsync.isLoading;
    final registeredVenvs =
        venvAsync.valueOrNull?.registeredVenvs ?? [];

    if (isLoading && registeredVenvs.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                context.l10n.venvRegisteredSubtitle,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: Colors.grey,
                    ),
              ),
            ),
            IconButton.filled(
              onPressed: () => ref.read(venvProvider.notifier).reload(),
              icon: const Icon(Icons.refresh),
              tooltip: context.l10n.refresh,
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.lg),
        if (registeredVenvs.isEmpty)
          Expanded(
            child: Center(
              child: StatusCard(
                title: context.l10n.noRegisteredVenvs,
                subtitle: context.l10n.noRegisteredVenvsSubtitle,
                status: StatusType.info,
              ),
            ),
          )
        else
          Expanded(
            child: ListView.builder(
              itemCount: registeredVenvs.length,
              itemBuilder: (context, index) => _buildVenvCard(
                registeredVenvs[index],
                showRegister: false,
                showRemove: true,
              ),
            ),
          ),
      ],
    );
  }

  // ── Tab 2: Scan existing venvs ──
  Widget _buildScanTab() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          context.l10n.scanSubtitle,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: Colors.grey,
              ),
        ),
        const SizedBox(height: AppSpacing.lg),
        Row(
          children: [
            Expanded(
              child: DirectoryPickerField(
                label: context.l10n.scanDirectory,
                value: _scanDir,
                onChanged: (v) => setState(() => _scanDir = v),
              ),
            ),
            const SizedBox(width: AppSpacing.md),
            FilledButton.icon(
              onPressed:
                  (_scanning || _scanDir.isEmpty) ? null : _scanForVenvs,
              icon: _scanning
                  ? const SizedBox(
                      width: AppIconSize.md,
                      height: AppIconSize.md,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.search),
              label: Text(_scanning ? context.l10n.scanning : context.l10n.scan),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.lg),
        if (_scanning)
          Expanded(
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const CircularProgressIndicator(),
                  const SizedBox(height: AppSpacing.lg),
                  Text(context.l10n.scanningVenvs),
                ],
              ),
            ),
          )
        else if (_foundVenvs.isEmpty && _scanDir.isNotEmpty)
          Expanded(
            child: Center(
              child: StatusCard(
                title: context.l10n.noVenvsFound,
                subtitle: context.l10n.noVenvsFoundSubtitle,
                status: StatusType.info,
              ),
            ),
          )
        else
          Expanded(
            child: ListView.builder(
              itemCount: _foundVenvs.length,
              itemBuilder: (context, index) => _buildVenvCard(
                _foundVenvs[index],
                showRegister: true,
                showRemove: false,
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildVenvCard(
    VenvInfo venv, {
    bool showRegister = false,
    bool showRemove = false,
  }) {
    final registeredVenvs =
        ref.watch(venvProvider).valueOrNull?.registeredVenvs ?? [];
    final isAlreadyRegistered =
        registeredVenvs.any((v) => v.path == venv.path);

    return Card(
      margin: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: Padding(
        padding: AppSpacing.cardPadding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  venv.isValid ? Icons.check_circle : Icons.error,
                  color: venv.isValid ? Colors.green : Colors.red,
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    venv.name,
                    style: const TextStyle(
                      fontSize: AppFontSize.lg,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                if (venv.isValid && venv.pythonVersion.isNotEmpty)
                  Chip(
                    avatar: const Icon(Icons.code, size: AppIconSize.md),
                    label: Text('Python ${venv.pythonVersion}'),
                  ),
                // Actions
                if (showRegister && !isAlreadyRegistered)
                  IconButton(
                    onPressed: () =>
                        _registerVenv(venv, ref.read(venvProvider.notifier)),
                    icon: const Icon(Icons.bookmark_add),
                    tooltip: context.l10n.registerThisVenv,
                  ),
                if (showRegister && isAlreadyRegistered)
                  Chip(
                    avatar: const Icon(Icons.bookmark, size: AppIconSize.md),
                    label: Text(context.l10n.registeredChip),
                  ),
                if (showRemove) ...[
                  if (venv.isValid) ...[
                    IconButton(
                      onPressed: () => _showPackages(venv),
                      icon: const Icon(Icons.list_alt),
                      tooltip: context.l10n.listInstalledPackages,
                    ),
                    IconButton(
                      onPressed: () => _pipInstallPackage(venv),
                      icon: const Icon(Icons.add_box),
                      tooltip: context.l10n.pipInstallPackage,
                    ),
                    IconButton(
                      onPressed: () => _installRequirements(venv),
                      icon: const Icon(Icons.install_desktop),
                      tooltip: context.l10n.installRequirements,
                    ),
                  ],
                  IconButton(
                    onPressed: () => _renameVenv(venv),
                    icon: const Icon(Icons.edit),
                    tooltip: context.l10n.rename,
                  ),
                  IconButton(
                    onPressed: () => _deleteVenv(venv),
                    icon: const Icon(Icons.delete),
                    tooltip: context.l10n.delete,
                    color: Colors.red,
                  ),
                ],
              ],
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              venv.path,
              style: TextStyle(
                fontFamily: 'monospace',
                fontSize: AppFontSize.sm,
                color: Colors.grey.shade500,
              ),
            ),
            if (venv.pipVersion.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.sm),
              Row(
                children: [
                  Chip(
                    avatar: const Icon(Icons.inventory_2, size: AppIconSize.md),
                    label: Text('pip ${venv.pipVersion}'),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Chip(
                    avatar: Icon(
                      venv.isValid ? Icons.check : Icons.close,
                      size: AppIconSize.md,
                      color: venv.isValid ? Colors.green : Colors.red,
                    ),
                    label: Text(venv.isValid ? context.l10n.valid : context.l10n.broken),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  // ── Tab 3: Create new venv ──
  Widget _buildCreateTab() {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          context.l10n.createVenvSubtitle,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: Colors.grey,
              ),
        ),
        const SizedBox(height: AppSpacing.lg),

        // Python selector
        DropdownButtonFormField<PythonInfo>(
          initialValue: _selectedPython,
          decoration: InputDecoration(
            labelText: context.l10n.pythonVersionLabel,
            border: const OutlineInputBorder(),
            isDense: true,
          ),
          items: _pythons
              .map((p) => DropdownMenuItem(
                    value: p,
                    child:
                        Text(context.l10n.pythonVersionDetail(p.version, p.executablePath)),
                  ))
              .toList(),
          onChanged: (v) => setState(() => _selectedPython = v),
          hint: Text(context.l10n.noPythonWithVenv),
        ),
        const SizedBox(height: AppSpacing.lg),

        // Target directory
        DirectoryPickerField(
          label: context.l10n.targetDirectory,
          value: _targetDir,
          onChanged: (v) => setState(() => _targetDir = v),
        ),
        const SizedBox(height: AppSpacing.lg),

        // Venv name
        TextField(
          controller: _venvNameController,
          decoration: InputDecoration(
            labelText: context.l10n.venvName,
            border: const OutlineInputBorder(),
            isDense: true,
            hintText: context.l10n.venvNameHint,
          ),
        ),
        const SizedBox(height: AppSpacing.xl),

        // Create button
        FilledButton.icon(
          onPressed:
              (_creating || _selectedPython == null || _targetDir.isEmpty)
                  ? null
                  : _createVenv,
          icon: _creating
              ? const SizedBox(
                  width: AppIconSize.md,
                  height: AppIconSize.md,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : const Icon(Icons.add_circle),
          label: Text(_creating ? context.l10n.creating : context.l10n.createVenv),
        ),
        const SizedBox(height: AppSpacing.xl),

        // Output
        Expanded(child: LogOutput(lines: _logs)),
      ],
    );
  }
}
