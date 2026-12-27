import 'dart:io';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:odoo_auto_config/constants/app_constants.dart';
import 'package:odoo_auto_config/models/project_info.dart';
import 'package:odoo_auto_config/l10n/l10n_extension.dart';
import 'package:odoo_auto_config/services/odoo_conf_service.dart';
import 'package:odoo_auto_config/services/odoo_launch_config_service.dart';
import 'package:odoo_auto_config/services/postgres_service.dart';
import 'package:odoo_auto_config/services/project_ports.dart';
import 'package:odoo_auto_config/services/storage_service.dart';
import 'create_db_dialog.dart';
import 'project_database.dart';

class ProjectInfoDialog extends StatefulWidget {
  final ProjectInfo project;
  final String? domain;
  final String domainSuffix;

  /// Where other ports than the project's are in use; the next save retries.
  final List<PortMismatch> portMismatches;
  final void Function(String dbName) onDbChanged;
  final Future<void> Function(ProjectInfo updated) onSaved;
  final Future<void> Function(ProjectInfo proj) onNginxSetup;
  final Future<void> Function(ProjectInfo proj) onNginxRemove;

  /// Test-only seam: khi non-null, `_loadDatabases()` gọi hàm này thay vì
  /// PostgresService/Process.run thật — cho phép widget test verify reload
  /// callback fires (vd sau khi tạo DB mới) mà không cần Docker/Postgres.
  /// Mặc định null → hành vi production giữ nguyên.
  @visibleForTesting
  final Future<void> Function()? loadDatabasesOverride;

  const ProjectInfoDialog({
    super.key,
    required this.project,
    this.domain,
    this.domainSuffix = '',
    this.portMismatches = const [],
    required this.onDbChanged,
    required this.onSaved,
    required this.onNginxSetup,
    required this.onNginxRemove,
    this.loadDatabasesOverride,
  });

  @override
  State<ProjectInfoDialog> createState() => _ProjectInfoDialogState();
}

class _ProjectInfoDialogState extends State<ProjectInfoDialog> {
  final _dbNameController = TextEditingController();
  late final TextEditingController _nameController;
  late final TextEditingController _descriptionController;
  late final TextEditingController _httpPortController;
  late final TextEditingController _lpPortController;
  final _gitOrgController = TextEditingController();
  List<String>? _databases;
  Object? _dbLoadError; // last failure while listing databases
  bool _editing = false;
  String? _gitScriptPath;

  @override
  void initState() {
    super.initState();
    final proj = widget.project;
    _nameController = TextEditingController(text: proj.name);
    _descriptionController = TextEditingController(text: proj.description);
    _httpPortController = TextEditingController(text: '${proj.httpPort}');
    _lpPortController = TextEditingController(text: '${proj.longpollingPort}');
    _dbNameController.text = proj.name
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9_]'), '_');
    _loadDatabases();
    _loadGitConfig(proj.path);
  }

  @override
  void dispose() {
    _dbNameController.dispose();
    _nameController.dispose();
    _descriptionController.dispose();
    _httpPortController.dispose();
    _lpPortController.dispose();
    _gitOrgController.dispose();
    super.dispose();
  }

  Future<void> _loadGitConfig(String projectPath) async {
    final shPath = p.join(projectPath, 'git-repositories.sh');
    final ps1Path = p.join(projectPath, 'git-repositories.ps1');
    if (File(ps1Path).existsSync()) {
      _gitScriptPath = ps1Path;
    } else if (File(shPath).existsSync()) {
      _gitScriptPath = shPath;
    }

    if (_gitScriptPath == null) {
      if (mounted) setState(() {});
      return;
    }

    final content = await File(_gitScriptPath!).readAsString();
    final orgMatch = RegExp(r'ORG_NAME\s*=\s*"([^"]*)"').firstMatch(content);

    if (mounted) {
      setState(() {
        _gitOrgController.text = orgMatch?.group(1) ?? '';
      });
    }
  }

  Future<void> _loadDatabases() async {
    if (widget.loadDatabasesOverride != null) {
      await widget.loadDatabasesOverride!();
      return;
    }
    _databases = null;
    _dbLoadError = null;
    try {
      final launch = await OdooLaunchConfigService.resolve(widget.project.path);
      final server = await OdooConfService.dbServer(launch);
      final container = await PostgresService.containerFor(server);
      _databases = await PostgresService.listDatabases(container, server.user);
    } catch (e) {
      debugPrint(
          '[ProjectInfoDialog] databases of ${widget.project.path}: $e');
      _dbLoadError = e;
    }
  }

  Future<void> _showCreateDbDialog() async {
    final OdooLaunchConfig launch;
    final OdooDbServer server;
    try {
      launch = await OdooLaunchConfigService.resolve(widget.project.path);
      server = await OdooConfService.dbServer(launch);
    } catch (e) {
      debugPrint(
          '[ProjectInfoDialog] db settings of ${widget.project.path}: $e');
      if (mounted) _showProblem(context.l10n.dbFailed(e.toString()));
      return;
    }
    if (!mounted) return;
    AppDialog.show(
      context: context,
      builder: (ctx) => CreateDbDialog(
        defaultName: _dbNameController.text,
        launch: launch,
        server: server,
        onCreated: (dbName) {
          setState(() => _dbNameController.text = dbName);
          widget.onDbChanged(dbName);
          _loadDatabases();
        },
      ),
    );
  }

  Future<void> _selectDatabase() async {
    // Load databases if not yet loaded
    if (_databases == null || _databases!.isEmpty) {
      await _loadDatabases();
    }
    if (_databases == null || _databases!.isEmpty) {
      if (mounted) {
        final error = _dbLoadError;
        final l10n = context.l10n;
        _showProblem(error == null
            ? l10n.noDatabases
            : l10n.listDatabasesFailed(databaseProblem(l10n, error)));
      }
      return;
    }
    if (!mounted) return;
    final selected = await AppDialog.show<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text(context.l10n.selectDatabase),
        children: _databases!.map((db) => SimpleDialogOption(
          onPressed: () => Navigator.pop(ctx, db),
          child: Row(
            children: [
              const Icon(Icons.storage, size: 20),
              const SizedBox(width: AppSpacing.sm),
              Text(db, style: const TextStyle(fontFamily: 'monospace')),
            ],
          ),
        )).toList(),
      ),
    );
    if (selected == null || !mounted) return;

    setState(() => _dbNameController.text = selected);
    final problem =
        await linkDatabase(context.l10n, widget.project.path, selected);
    widget.onDbChanged(selected);
    if (problem != null && mounted) _showProblem(problem);
  }

  void _showProblem(String message) =>
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(message), backgroundColor: Colors.red),
      );

  Future<void> _saveChanges() async {
    final newName = _nameController.text.trim();
    final newDesc = _descriptionController.text.trim();
    final newHttp = int.tryParse(_httpPortController.text) ?? widget.project.httpPort;
    final newLp = int.tryParse(_lpPortController.text) ?? widget.project.longpollingPort;

    // Check port conflict
    final conflict = await StorageService.checkPortConflict(newHttp, newLp, widget.project.path);
    if (conflict != null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(conflict), backgroundColor: Colors.red),
      );
      return;
    }

    final updated = ProjectInfo(
      name: newName,
      path: widget.project.path,
      description: newDesc,
      httpPort: newHttp,
      longpollingPort: newLp,
      createdAt: widget.project.createdAt,
    );

    // Update git script if exists
    if (_gitScriptPath != null) {
      final file = File(_gitScriptPath!);
      if (await file.exists()) {
        var content = await file.readAsString();
        final newOrg = _gitOrgController.text.trim();
        if (newOrg.isNotEmpty) {
          content = content.replaceFirstMapped(
              RegExp(r'(ORG_NAME\s*=\s*)"[^"]*"'),
              (m) => '${m[1]}"$newOrg"');
        }
        await file.writeAsString(content);
      }
    }

    await widget.onSaved(updated);
    if (mounted) {
      setState(() => _editing = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.l10n.saved)),
      );
    }
  }


  @override
  Widget build(BuildContext context) {
    final proj = widget.project;

    return AlertDialog(
      title: Row(
        children: [
          Icon(_editing ? Icons.edit : Icons.info_outline),
          const SizedBox(width: AppSpacing.sm),
          Expanded(child: Text(_editing ? context.l10n.editProject : proj.name)),
          if (!_editing)
            IconButton(
              onPressed: () => setState(() => _editing = true),
              icon: const Icon(Icons.edit),
              tooltip: context.l10n.edit,
            ),
          AppDialog.closeButton(context),
        ],
      ),
      content: SizedBox(
        width: AppDialog.widthMd,
        child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: AppDialog.contentMaxHeight(context),
            ),
            child: SingleChildScrollView(
          child: _editing ? _buildEditView() : _buildInfoView(),
        ),
        ),
      ),
      actions: [
        if (_editing)
          FilledButton(
            onPressed: _nameController.text.trim().isNotEmpty ? _saveChanges : null,
            child: Text(context.l10n.save),
          ),
      ],
    );
  }

  Widget _buildInfoView() {
    final proj = widget.project;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _infoRow(Icons.folder, context.l10n.projectDirectory, proj.path),
        const SizedBox(height: AppSpacing.md),
        _infoRow(Icons.lan, 'HTTP Port', '${proj.httpPort}'),
        const SizedBox(height: AppSpacing.sm),
        _infoRow(Icons.lan, 'Longpolling Port', '${proj.longpollingPort}'),
        ..._portWarnings(),
        const SizedBox(height: AppSpacing.md),
        _infoRow(
          Icons.dns,
          context.l10n.projectInfoDomain,
          widget.domain != null
              ? 'https://${widget.domain}'
              : context.l10n.projectInfoNginxNotSetup,
          valueColor: widget.domain != null ? Colors.green : Colors.orange,
        ),
        _infoRow(
          Icons.storage,
          'Database',
          proj.hasDb ? proj.dbName! : '—',
          valueColor: proj.hasDb ? null : Colors.grey,
        ),
        if (proj.description.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.md),
          _infoRow(Icons.description, context.l10n.descriptionOptional,
              proj.description),
        ],

        // Nginx section
        const SizedBox(height: AppSpacing.lg),
        const Divider(),
        const SizedBox(height: AppSpacing.sm),
        Text('Nginx', style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: AppSpacing.sm),
        if (proj.hasNginx) ...[
          _infoRow(Icons.dns, 'Domain',
              'https://${widget.domain ?? '${proj.nginxSubdomain}${widget.domainSuffix}'}',
              valueColor: Colors.green),
          const SizedBox(height: AppSpacing.sm),
          FilledButton.tonalIcon(
            onPressed: () => widget.onNginxRemove(proj),
            icon: const Icon(Icons.delete, size: AppIconSize.md),
            label: Text(context.l10n.nginxRemove),
            style: FilledButton.styleFrom(foregroundColor: Colors.red),
          ),
        ] else
          FilledButton.icon(
            onPressed: () => widget.onNginxSetup(proj),
            icon: const Icon(Icons.add, size: AppIconSize.md),
            label: Text(context.l10n.nginxSetup),
          ),

        // Database actions
        const SizedBox(height: AppSpacing.lg),
        const Divider(),
        const SizedBox(height: AppSpacing.sm),
        Text(context.l10n.databaseSection, style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: AppSpacing.sm),
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: () => _showCreateDbDialog(),
                icon: const Icon(Icons.add),
                label: Text(context.l10n.createDatabase),
              ),
            ),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: FilledButton.tonalIcon(
                onPressed: _selectDatabase,
                icon: const Icon(Icons.list),
                label: Text(context.l10n.importDatabase),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildEditView() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Path (read-only)
        _infoRow(Icons.folder, context.l10n.projectDirectory, widget.project.path),
        const SizedBox(height: AppSpacing.lg),

        // Name
        TextField(
          controller: _nameController,
          decoration: InputDecoration(
            labelText: context.l10n.projectName,
            border: const OutlineInputBorder(),
            isDense: true,
          ),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: AppSpacing.lg),

        // Description
        TextField(
          controller: _descriptionController,
          decoration: InputDecoration(
            labelText: context.l10n.descriptionOptional,
            border: const OutlineInputBorder(),
            isDense: true,
          ),
        ),
        const SizedBox(height: AppSpacing.lg),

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
              ),
            ),
            const SizedBox(width: AppSpacing.lg),
            Expanded(
              child: TextField(
                controller: _lpPortController,
                decoration: InputDecoration(
                  labelText: context.l10n.longpollingPort,
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
                keyboardType: TextInputType.number,
              ),
            ),
          ],
        ),
        ..._portWarnings(),

        // Git config (if script exists)
        if (_gitScriptPath != null) ...[
          const SizedBox(height: AppSpacing.lg),
          const Divider(),
          const SizedBox(height: AppSpacing.sm),
          Text(context.l10n.gitRepositoriesSection,
              style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: AppSpacing.md),
          TextField(
            controller: _gitOrgController,
            decoration: InputDecoration(
              labelText: context.l10n.gitOrg,
              hintText: context.l10n.gitOrgHint,
              border: const OutlineInputBorder(),
              isDense: true,
            ),
          ),
        ],
      ],
    );
  }

  List<Widget> _portWarnings() => [
        for (final mismatch in widget.portMismatches) ...[
          const SizedBox(height: AppSpacing.sm),
          Text(
            context.l10n.portMismatch(mismatch.place, mismatch.ports),
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ],
      ];

  Widget _infoRow(IconData icon, String label, String value, {Color? valueColor}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: AppIconSize.lg, color: Colors.grey),
          const SizedBox(width: AppSpacing.sm),
          SizedBox(
            width: 170,
            child: Text(label,
                style: TextStyle(
                    color: Colors.grey.shade600, fontSize: AppFontSize.xl)),
          ),
          Expanded(
            child: SelectableText(
              value,
              style: TextStyle(
                fontFamily: 'monospace',
                fontSize: AppFontSize.xl,
                color: valueColor,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
