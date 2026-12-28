import 'dart:io';
import 'package:flutter/material.dart';
import 'package:odoo_auto_config/constants/app_constants.dart';
import 'package:odoo_auto_config/l10n/app_localizations.dart';
import 'package:odoo_auto_config/l10n/l10n_extension.dart';
import 'package:odoo_auto_config/services/odoo_conf_service.dart';
import 'package:odoo_auto_config/services/odoo_database_check.dart';
import 'package:odoo_auto_config/services/odoo_launch_config_service.dart';
import 'package:odoo_auto_config/services/postgres_service.dart';
import 'package:odoo_auto_config/widgets/log_output.dart';
import 'project_database.dart';

class CreateDbDialog extends StatefulWidget {
  final String defaultName;
  final OdooLaunchConfig launch;
  final OdooDbServer server;
  final void Function(String dbName) onCreated;

  const CreateDbDialog({
    super.key,
    required this.defaultName,
    required this.launch,
    required this.server,
    required this.onCreated,
  });

  @override
  State<CreateDbDialog> createState() => _CreateDbDialogState();
}

class _CreateDbDialogState extends State<CreateDbDialog> {
  late final TextEditingController _nameController;
  String _language = 'en_US';
  bool _demoData = false;
  bool _creating = false;
  final List<String> _logLines = [];

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.defaultName);
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    final dbName = _nameController.text.trim();
    if (dbName.isEmpty) return;
    final l10n = context.l10n;

    setState(() {
      _creating = true;
      _logLines.clear();
    });
    context.setDialogRunning(true);

    try {
      await _createAndInitialize(dbName, l10n);
    } catch (e) {
      final problem = databaseProblem(l10n, e);
      debugPrint('[CreateDbDialog] creating $dbName failed: $problem');
      _log('[ERROR] $problem');
    } finally {
      if (mounted) {
        setState(() => _creating = false);
        context.setDialogRunning(false);
      }
    }
  }

  void _log(String line) {
    if (mounted) setState(() => _logLines.add(line));
  }

  Future<void> _createAndInitialize(
      String dbName, AppLocalizations l10n) async {
    // Step 1: Create PostgreSQL database via Docker
    _log('[+] Creating PostgreSQL database "$dbName"...');
    final container = await PostgresService.containerFor(widget.server);
    final created = await PostgresService.createDatabase(
        container, widget.server.user, dbName);
    _log(created
        ? '[+] Database "$dbName" created'
        : '[WARN] Database "$dbName" already exists and is empty, initializing...');

    // Step 2: Initialize Odoo
    final launch = widget.launch;
    if (!launch.isRunnable || launch.confPath == null) {
      _log('[+] Database created. Start Odoo to initialize modules.');
      if (launch.python == null) _log('[WARN] Python not found');
      if (launch.odooBin == null) _log('[WARN] odoo-bin not found');
      if (launch.confPath == null) _log('[WARN] odoo.conf not found');
      if (mounted) widget.onCreated(dbName);
      return;
    }

    await OdooDatabaseCheck.requireEmpty(launch, widget.server, dbName);

    _log('');
    _log('[+] Initializing Odoo database (this may take a few minutes)...');

    final args = [
      launch.odooBin!,
      '-c', launch.confPath!,
      ...widget.server.args,
      '-d', dbName,
      '-i', 'base',
      '--stop-after-init',
      '--load-language=$_language',
      if (!_demoData) '--without-demo=all',
    ];

    final process = await Process.start(
      launch.python!,
      args,
      runInShell: true,
      workingDirectory: launch.workingDirectory,
    );

    void logLines(String data) {
      for (final line in data.split('\n')) {
        if (line.trim().isNotEmpty) _log(line.trim());
      }
    }

    process.stdout.transform(const SystemEncoding().decoder).listen(logLines);
    process.stderr.transform(const SystemEncoding().decoder).listen(logLines);

    final exitCode = await process.exitCode;
    _log('');
    if (exitCode != 0) {
      _log('[ERROR] Odoo init failed with exit code $exitCode');
      return;
    }
    final problem = await linkDatabase(l10n, launch.workingDirectory, dbName);
    _log(problem == null ? '[+] Updated odoo.conf' : '[WARN] $problem');
    _log('[+] ${l10n.dbCreated(dbName)}');
    if (mounted) widget.onCreated(dbName);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Row(
        children: [
          Text(context.l10n.createDatabase),
          const Spacer(),
          AppDialog.closeButton(context),
        ],
      ),
      content: SizedBox(
        width: AppDialog.widthSm,
        child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: AppDialog.contentMaxHeight(context),
            ),
            child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: _nameController,
                decoration: InputDecoration(
                  labelText: context.l10n.projectInfoDbName,
                  hintText: context.l10n.projectInfoDbNameHint,
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
                enabled: !_creating,
              ),
              const SizedBox(height: AppSpacing.md),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: _language,
                      decoration: InputDecoration(
                        labelText: context.l10n.language,
                        border: const OutlineInputBorder(),
                        isDense: true,
                      ),
                      items: const [
                        DropdownMenuItem(value: 'en_US', child: Text('English')),
                        DropdownMenuItem(value: 'vi_VN', child: Text('Tiếng Việt')),
                        DropdownMenuItem(value: 'ko_KR', child: Text('한국어')),
                        DropdownMenuItem(value: 'fr_FR', child: Text('Français')),
                        DropdownMenuItem(value: 'de_DE', child: Text('Deutsch')),
                        DropdownMenuItem(value: 'ja_JP', child: Text('日本語')),
                        DropdownMenuItem(value: 'zh_CN', child: Text('中文(简体)')),
                      ],
                      onChanged: _creating ? null : (v) => setState(() => _language = v!),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  FilterChip(
                    label: Text(context.l10n.demoData),
                    selected: _demoData,
                    onSelected: _creating ? null : (v) => setState(() => _demoData = v),
                  ),
                ],
              ),
              if (_logLines.isNotEmpty) ...[
                const SizedBox(height: AppSpacing.lg),
                LogOutput(lines: _logLines, height: AppDialog.logHeightLg),
              ],
            ],
          ),
        ),
        ),
      ),
      actions: [
        FilledButton.icon(
          onPressed: _creating || _nameController.text.trim().isEmpty ? null : _create,
          icon: _creating
              ? const SizedBox(width: AppIconSize.md, height: AppIconSize.md, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.add),
          label: Text(_creating ? context.l10n.creatingDatabase : context.l10n.createDatabase),
        ),
      ],
    );
  }
}
