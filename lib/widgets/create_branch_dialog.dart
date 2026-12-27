import 'package:flutter/material.dart';

import 'package:odoo_auto_config/constants/app_constants.dart';
import 'package:odoo_auto_config/l10n/l10n_extension.dart';

/// The name typed for a new branch, and which of the listed bases to start from.
typedef NewBranch = ({String name, String base});

/// Asks for the name and base of a new branch; pops a [NewBranch].
class CreateBranchDialog extends StatefulWidget {
  final List<String> bases;
  final String? initialBase;

  const CreateBranchDialog({
    super.key,
    required this.bases,
    required this.initialBase,
  });

  @override
  State<CreateBranchDialog> createState() => _CreateBranchDialogState();
}

class _CreateBranchDialogState extends State<CreateBranchDialog> {
  final _controller = TextEditingController();
  late String? _base = widget.initialBase;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _controller.text.trim();
    if (name.isEmpty) return;
    Navigator.pop<NewBranch>(context, (name: name, base: _base ?? ''));
  }

  @override
  Widget build(BuildContext context) {
    final hasName = _controller.text.trim().isNotEmpty;
    return AlertDialog(
      title: Row(
        children: [
          Text(context.l10n.gitBranchCreateTitle),
          const Spacer(),
          AppDialog.closeButton(context),
        ],
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _controller,
            autofocus: true,
            decoration: InputDecoration(
              labelText: context.l10n.gitBranchNameLabel,
              hintText: context.l10n.gitBranchNameHint,
              border: const OutlineInputBorder(),
              isDense: true,
            ),
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _submit(),
          ),
          const SizedBox(height: AppSpacing.lg),
          DropdownButtonFormField<String>(
            initialValue: _base,
            decoration: InputDecoration(
              labelText: context.l10n.gitBranchBaseBranch,
              border: const OutlineInputBorder(),
              isDense: true,
            ),
            isExpanded: true,
            items: [
              for (final base in widget.bases)
                DropdownMenuItem(value: base, child: Text(base)),
            ],
            onChanged: (base) => setState(() => _base = base),
          ),
        ],
      ),
      actions: [
        FilledButton(
          onPressed: hasName ? _submit : null,
          child: Text(context.l10n.gitBranchCreate),
        ),
      ],
    );
  }
}
