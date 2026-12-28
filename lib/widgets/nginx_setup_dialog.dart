import 'package:flutter/material.dart';
import 'package:odoo_auto_config/constants/app_constants.dart';
import 'package:odoo_auto_config/l10n/l10n_extension.dart';
import 'package:odoo_auto_config/services/nginx_service.dart';

/// Result from NginxSetupDialog.
/// [isLink] = true means user chose to link an existing conf (no new conf created).
/// [isLink] = false means user wants to create a new nginx conf.
typedef NginxSetupResult = ({String subdomain, int? port, bool isLink});

class NginxSetupDialog extends StatefulWidget {
  final String initialSubdomain;
  final String domainSuffix;
  final int? initialPort;
  final bool showPort;
  /// See [NginxService.getExistingSubdomains]; for conflict check & link
  final Set<String> existingSubdomains;
  /// Ports already proxied: port -> project name
  final Map<int, String> usedPorts;

  const NginxSetupDialog({
    super.key,
    required this.initialSubdomain,
    required this.domainSuffix,
    this.initialPort,
    this.showPort = false,
    this.existingSubdomains = const {},
    this.usedPorts = const {},
  });

  @override
  State<NginxSetupDialog> createState() => _NginxSetupDialogState();
}

class _NginxSetupDialogState extends State<NginxSetupDialog> {
  late final TextEditingController _subdomainController;
  late final TextEditingController _portController;

  @override
  void initState() {
    super.initState();
    _subdomainController =
        TextEditingController(text: widget.initialSubdomain);
    _portController = TextEditingController(
        text: widget.initialPort != null ? '${widget.initialPort}' : '');
  }

  @override
  void dispose() {
    _subdomainController.dispose();
    _portController.dispose();
    super.dispose();
  }

  String get _previewDomain =>
      '${_subdomainController.text}${widget.domainSuffix}';

  List<String> get _sortedExistingSubdomains =>
      widget.existingSubdomains.toList()..sort();

  static final _validSubdomain = RegExp(r'^[a-z0-9]([a-z0-9\-]*[a-z0-9])?$');

  String? get _subdomainError {
    final sub = _subdomainController.text.trim();
    if (sub.isEmpty) return null;
    if (!_validSubdomain.hasMatch(sub)) {
      return context.l10n.nginxInvalidSubdomain;
    }
    // Compared as file names: a new conf must not replace an existing one.
    final confName = NginxService.getConfFileName(sub);
    if (widget.existingSubdomains
        .any((s) => NginxService.getConfFileName(s) == confName)) {
      return context.l10n.nginxDomainConflict;
    }
    return null;
  }

  String? get _portError {
    if (!widget.showPort) return null;
    final portText = _portController.text.trim();
    if (portText.isEmpty) return null;
    final port = int.tryParse(portText);
    if (port == null || port <= 0) return null;
    final owner = widget.usedPorts[port];
    if (owner != null) {
      return context.l10n.nginxPortConflict(port, owner);
    }
    return null;
  }

  bool get _isValid {
    if (_subdomainController.text.trim().isEmpty) return false;
    if (_subdomainError != null) return false;
    if (widget.showPort) {
      final port = int.tryParse(_portController.text.trim());
      if (port == null || port <= 0) return false;
      if (_portError != null) return false;
    }
    return true;
  }

  void _submit() {
    if (!_isValid) return;
    final subdomain = _subdomainController.text.trim();
    final port = widget.showPort
        ? int.tryParse(_portController.text.trim())
        : null;
    Navigator.pop(
      context,
      (subdomain: subdomain, port: port, isLink: false),
    );
  }

  void _linkExisting(String subdomain) {
    Navigator.pop(
      context,
      (subdomain: subdomain, port: null as int?, isLink: true),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Row(
        children: [
          Text(context.l10n.nginxSetup),
          const Spacer(),
          AppDialog.closeButton(context),
        ],
      ),
      content: SizedBox(
        width: AppDialog.widthSm,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _subdomainController,
              decoration: InputDecoration(
                labelText: context.l10n.nginxSubdomain,
                border: const OutlineInputBorder(),
                isDense: true,
                suffixText: widget.domainSuffix,
                errorText: _subdomainError,
              ),
              onChanged: (_) => setState(() {}),
              autofocus: true,
            ),
            if (widget.showPort) ...[
              const SizedBox(height: AppSpacing.lg),
              TextField(
                controller: _portController,
                decoration: InputDecoration(
                  labelText: context.l10n.wsPort,
                  hintText: context.l10n.wsPortHint,
                  border: const OutlineInputBorder(),
                  isDense: true,
                  errorText: _portError,
                ),
                keyboardType: TextInputType.number,
                onChanged: (_) => setState(() {}),
              ),
            ],
            const SizedBox(height: AppSpacing.lg),
            Text(
              context.l10n.nginxPreviewDomain(_previewDomain),
              style: TextStyle(
                fontFamily: 'monospace',
                fontSize: AppFontSize.sm,
                color: _subdomainError == null
                    ? Theme.of(context).colorScheme.primary
                    : Colors.red,
              ),
            ),
            if (widget.existingSubdomains.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.lg),
              const Divider(),
              const SizedBox(height: AppSpacing.sm),
              Text(
                context.l10n.nginxLink,
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: AppSpacing.sm),
              Container(
                height: AppDialog.listHeight,
                width: double.infinity,
                decoration: BoxDecoration(
                  border: Border.all(color: Colors.grey.shade700),
                  borderRadius: AppRadius.mediumBorderRadius,
                ),
                child: ListView.builder(
                  padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
                  itemCount: _sortedExistingSubdomains.length,
                  itemBuilder: (context, i) {
                    final sub = _sortedExistingSubdomains[i];
                    return InkWell(
                      onTap: () => _linkExisting(sub),
                      mouseCursor: SystemMouseCursors.click,
                      borderRadius: AppRadius.smallBorderRadius,
                      child: ListTile(
                        leading: const Icon(Icons.dns, color: Colors.green),
                        title: Text(sub),
                        subtitle: Text('$sub${widget.domainSuffix}'),
                        dense: true,
                        shape: RoundedRectangleBorder(
                          borderRadius: AppRadius.smallBorderRadius,
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        FilledButton(
          onPressed: _isValid ? _submit : null,
          child: Text(context.l10n.nginxSetup),
        ),
      ],
    );
  }
}
