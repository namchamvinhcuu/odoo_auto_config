import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import 'package:odoo_auto_config/l10n/l10n_extension.dart';
import 'package:odoo_auto_config/providers/unreadable_config_provider.dart';
import 'package:odoo_auto_config/services/platform_service.dart';
import 'package:odoo_auto_config/services/storage_service.dart';

/// Tells the user that the app cannot read its config, where their data is and how
/// to get it back. Takes no space when there is nothing to report.
class UnreadableConfigBanner extends ConsumerWidget {
  const UnreadableConfigBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final config = ref.watch(unreadableConfigProvider);
    if (config == null) return const SizedBox.shrink();

    final colors = Theme.of(context).colorScheme;
    return MaterialBanner(
      content: Text(
        config.movedAside
            ? context.l10n.configUnreadableMovedAside(
                config.path, StorageService.originalNameOf(config.path))
            : context.l10n.configUnreadableInPlace(config.path),
        style: TextStyle(color: colors.onErrorContainer),
      ),
      leading: Icon(Icons.warning_amber, color: colors.error),
      backgroundColor: colors.errorContainer,
      actions: [
        TextButton(
          onPressed: () => _openFolder(context, p.dirname(config.path)),
          child: Text(context.l10n.openFolder),
        ),
        TextButton(
          onPressed: () =>
              ref.read(unreadableConfigProvider.notifier).dismiss(),
          child: Text(context.l10n.dismiss),
        ),
      ],
    );
  }

  Future<void> _openFolder(BuildContext context, String folder) async {
    final opened = await PlatformService.openInFileManager(folder);
    if (opened || !context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(context.l10n.couldNotOpen(folder))),
    );
  }
}
