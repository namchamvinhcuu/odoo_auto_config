import 'package:flutter/material.dart';
import 'package:odoo_auto_config/constants/app_constants.dart';
import 'package:odoo_auto_config/l10n/l10n_extension.dart';
import 'package:odoo_auto_config/services/platform_service.dart';
import 'package:odoo_auto_config/widgets/log_output.dart';

class VscodeInstallDialog extends StatefulWidget {
  const VscodeInstallDialog({super.key});

  @override
  State<VscodeInstallDialog> createState() => _VscodeInstallDialogState();
}

class _VscodeInstallDialogState extends State<VscodeInstallDialog> {
  bool _installing = false;
  bool _installed = false;
  final List<String> _logLines = [];

  Future<void> _install() async {
    setState(() {
      _installing = true;
      _logLines.clear();
    });
    context.setDialogRunning(true);
    final exitCode = await PlatformService.installVscode((line) {
      if (mounted) setState(() => _logLines.add(line));
    });
    if (!mounted) return;
    setState(() {
      _installing = false;
      _installed = exitCode == 0;
    });
    context.setDialogRunning(false);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(context.l10n.installVscode),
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
            Text(
              context.l10n.installVscodeSubtitle,
              style: Theme.of(context)
                  .textTheme
                  .bodyMedium
                  ?.copyWith(color: Colors.grey),
            ),
            if (_logLines.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.lg),
              LogOutput(lines: _logLines, height: AppDialog.logHeightMd),
            ],
          ],
          ),
        ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _installing ? null : () => Navigator.pop(context),
          child: Text(context.l10n.close),
        ),
        if (!_installed)
          FilledButton.icon(
            onPressed: _installing ? null : _install,
            icon: _installing
                ? const SizedBox(
                    width: AppIconSize.md,
                    height: AppIconSize.md,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.download),
            label: Text(
                _installing ? context.l10n.installing : context.l10n.install),
          ),
      ],
    );
  }
}
