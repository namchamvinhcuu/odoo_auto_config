import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:odoo_auto_config/constants/app_constants.dart';
import 'package:odoo_auto_config/l10n/l10n_extension.dart';
import 'package:odoo_auto_config/models/workspace_info.dart';
import 'package:odoo_auto_config/providers/other_projects_provider.dart';
import 'package:odoo_auto_config/services/nginx_service.dart';
import 'package:odoo_auto_config/widgets/nginx_setup_dialog.dart';
import 'package:odoo_auto_config/screens/home_screen.dart';

/// Nginx setup, port change and removal for the Other Projects screen.
mixin OtherProjectsNginxActions<T extends ConsumerStatefulWidget>
    on ConsumerState<T> {
  Future<void> updateNginxPort(String subdomain, int? oldPort, int port) async {
    String? message;
    try {
      final warning = await NginxService.updateGenericPort(
        subdomain: subdomain,
        oldPort: oldPort,
        newPort: port,
      );
      if (warning != null && mounted) {
        message = context.l10n.nginxNotFullyApplied(warning);
      }
    } catch (e) {
      debugPrint('[OtherProjectsScreen] nginx port update failed for $subdomain: $e');
      if (mounted) message = context.l10n.nginxFailed(e.toString());
    }
    if (message == null || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), backgroundColor: Colors.red),
    );
  }

  Future<void> setupNginx(WorkspaceInfo ws) async {
    // Read before any await: switching tabs disposes this screen, and `ref`
    // must not be used after that, yet the workspace still has to be saved.
    final notifier = ref.read(otherProjectsProvider.notifier);
    final nginx = await NginxService.loadSettings();
    final suffix = (nginx['domainSuffix'] ?? '').toString();
    if (suffix.isEmpty || (nginx['confDir'] ?? '').toString().isEmpty) {
      HomeScreen.navigateToSettings(settingsTab: 4);
      return;
    }

    final confDir = (nginx['confDir'] ?? '').toString();
    final existingSubs = await NginxService.getExistingSubdomains(confDir);
    final usedPorts = await NginxService.getUsedPorts();

    if (!mounted) return;
    final result = await AppDialog.show<NginxSetupResult>(
      context: context,
      builder: (ctx) => NginxSetupDialog(
        initialSubdomain: NginxService.sanitizeSubdomain(ws.name),
        domainSuffix: suffix,
        initialPort: ws.port,
        showPort: true,
        existingSubdomains: existingSubs,
        usedPorts: usedPorts,
      ),
    );
    if (result == null) return;

    if (result.isLink) {
      try {
        final dotSuffix = suffix.startsWith('.') ? suffix : '.$suffix';
        final updated = ws.copyWith(nginxSubdomain: () => result.subdomain);
        await ref
            .read(otherProjectsProvider.notifier)
            .updateWorkspace(ws, updated);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                context.l10n.nginxLinked('${result.subdomain}$dotSuffix'),
              ),
            ),
          );
        }
      } catch (e) {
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

    final port = result.port ?? ws.port;
    if (port == null || port <= 0) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(context.l10n.nginxNoPort)));
      }
      return;
    }

    try {
      final (:domain, :warning) = await NginxService.setupGeneric(
        subdomain: result.subdomain,
        port: port,
      );
      // Save subdomain and port to workspace
      final updated = ws.copyWith(
        nginxSubdomain: () => result.subdomain,
        port: result.port ?? port,
      );
      await notifier.updateWorkspace(ws, updated);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          warning != null
              ? SnackBar(
                  content: Text(context.l10n.nginxNotFullyApplied(warning)),
                  backgroundColor: Colors.red,
                )
              : SnackBar(content: Text(context.l10n.nginxSetupSuccess(domain))),
        );
      }
    } catch (e) {
      debugPrint('[OtherProjectsScreen] nginx setup failed for ${ws.path}: $e');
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

  Future<void> removeNginx(WorkspaceInfo ws) async {
    final notifier = ref.read(otherProjectsProvider.notifier); // see setupNginx
    final subdomain = NginxService.sanitizeSubdomain(ws.name);
    final confirmed = await AppDialog.show<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            Text(context.l10n.nginxRemove),
            const Spacer(),
            AppDialog.closeButton(ctx),
          ],
        ),
        content: Text(context.l10n.nginxConfirmRemove(ws.name)),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            child: Text(context.l10n.nginxRemove),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      final nginx = await NginxService.loadSettings();
      final suffix = (nginx['domainSuffix'] ?? '').toString();
      final dotSuffix = suffix.startsWith('.') ? suffix : '.$suffix';
      final sub = ws.nginxSubdomain ?? subdomain;
      final warning = await NginxService.removeNginx(sub);
      // Clear subdomain from workspace
      final updated = ws.copyWith(nginxSubdomain: () => null);
      await notifier.updateWorkspace(ws, updated);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          warning != null
              ? SnackBar(
                  content: Text(context.l10n.nginxNotFullyApplied(warning)),
                  backgroundColor: Colors.red,
                )
              : SnackBar(
                  content:
                      Text(context.l10n.nginxRemoveSuccess('$sub$dotSuffix')),
                ),
        );
      }
    } catch (e) {
      debugPrint('[OtherProjectsScreen] nginx removal failed for ${ws.path}: $e');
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
}
