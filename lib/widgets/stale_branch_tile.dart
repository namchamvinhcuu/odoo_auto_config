import 'package:flutter/material.dart';

import 'package:odoo_auto_config/l10n/l10n_extension.dart';
import 'package:odoo_auto_config/services/git_branch_service.dart';

/// A branch in the two prune dialogs, with what would be lost by deleting it.
class StaleBranchTile extends StatelessWidget {
  final StaleBranch branch;
  final bool selected;
  final ValueChanged<bool> onChanged;

  const StaleBranchTile({
    super.key,
    required this.branch,
    required this.selected,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final unpushed = branch.unpushed;
    return CheckboxListTile(
      value: selected,
      onChanged: (v) => onChanged(v ?? false),
      title: Text(
        branch.name,
        style: const TextStyle(fontFamily: 'monospace'),
      ),
      subtitle: unpushed == 0
          ? null
          : Text(
              unpushed == null
                  ? context.l10n.gitBranchStaleUnknown
                  : context.l10n.gitBranchStaleUnpushed(unpushed),
              style: const TextStyle(color: Colors.orange),
            ),
      dense: true,
      controlAffinity: ListTileControlAffinity.leading,
    );
  }
}
