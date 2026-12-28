import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:odoo_auto_config/l10n/l10n_extension.dart';
import 'package:odoo_auto_config/providers/save_error_provider.dart';

/// Tells the user that a change is not in the config file, although the screen
/// may already show it. Takes no space when there is nothing to report.
class SaveErrorBanner extends ConsumerWidget {
  const SaveErrorBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final error = ref.watch(saveErrorProvider);
    if (error == null) return const SizedBox.shrink();

    final colors = Theme.of(context).colorScheme;
    return MaterialBanner(
      content: Text(
        context.l10n.configSaveFailed('$error'),
        style: TextStyle(color: colors.onErrorContainer),
        maxLines: 5,
        overflow: TextOverflow.ellipsis,
      ),
      leading: Icon(Icons.warning_amber, color: colors.error),
      backgroundColor: colors.errorContainer,
      actions: [
        TextButton(
          onPressed: () => ref.read(saveErrorProvider.notifier).dismiss(),
          child: Text(context.l10n.dismiss),
        ),
      ],
    );
  }
}
