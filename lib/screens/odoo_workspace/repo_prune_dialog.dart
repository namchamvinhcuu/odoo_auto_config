import 'package:flutter/material.dart';
import 'package:odoo_auto_config/constants/app_constants.dart';
import 'package:odoo_auto_config/l10n/l10n_extension.dart';
import 'package:odoo_auto_config/services/git_branch_service.dart';
import 'package:odoo_auto_config/widgets/stale_branch_tile.dart';

// ── Repo Prune Dialog ──

class RepoPruneDialog extends StatefulWidget {
  final List<StaleBranch> branches;

  const RepoPruneDialog({
    super.key,
    required this.branches,
  });

  @override
  State<RepoPruneDialog> createState() => _RepoPruneDialogState();
}

class _RepoPruneDialogState extends State<RepoPruneDialog> {
  late final Set<StaleBranch> _selected;

  @override
  void initState() {
    super.initState();
    _selected = widget.branches.where((b) => b.unpushed == 0).toSet();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Row(
        children: [
          Text(context.l10n.gitBranchStaleBranches),
          const Spacer(),
          AppDialog.closeButton(context),
        ],
      ),
      content: SizedBox(
        width: AppDialog.widthMd,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              context.l10n.gitBranchStaleDesc,
              style: TextStyle(
                color: Colors.grey.shade500,
                fontSize: AppFontSize.md,
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            ...widget.branches.map(
              (b) => StaleBranchTile(
                branch: b,
                selected: _selected.contains(b),
                onChanged: (v) =>
                    setState(() => v ? _selected.add(b) : _selected.remove(b)),
              ),
            ),
          ],
        ),
      ),
      actions: [
        if (_selected.isNotEmpty)
          FilledButton(
            onPressed: () => Navigator.pop(context, _selected.toList()),
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            child:
                Text(context.l10n.gitBranchDeleteCount(_selected.length)),
          ),
      ],
    );
  }
}
