import 'package:flutter/material.dart';
import 'package:odoo_auto_config/l10n/app_localizations.dart';
import 'package:odoo_auto_config/l10n/l10n_extension.dart';
import 'package:odoo_auto_config/services/storage_service.dart';

extension PatchResultMessage on PatchResult {
  /// Why nothing was saved, or null when the change was saved.
  ///
  /// When nginx was set up for the change, pass its [nginxDomain] and [warning]:
  /// the conf and hosts entry are there although nothing refers to them.
  String? problem(AppLocalizations l10n,
      {String? nginxDomain, String? warning}) {
    final reason = switch (this) {
      PatchResult.patched => null,
      PatchResult.missing when StorageService.isConfigUnreadable =>
        l10n.entryConfigUnreadable,
      PatchResult.missing => l10n.entryMissing,
      PatchResult.conflict => l10n.entryPathTaken,
    };
    if (reason == null) return null;
    return [
      reason,
      if (nginxDomain != null) l10n.nginxLeftBehind(nginxDomain),
      if (warning != null) l10n.nginxNotFullyApplied(warning),
    ].join('\n');
  }
}

/// For a caller that must stop on a [PatchResultMessage.problem].
class NotSavedException implements Exception {
  final String message;

  const NotSavedException(this.message);

  @override
  String toString() => message;
}

extension SaveProblemExt on BuildContext {
  /// Shows [PatchResultMessage.problem]. Returns whether there was one.
  bool showSaveProblem(PatchResult result,
      {String? nginxDomain, String? warning}) {
    final message =
        result.problem(l10n, nginxDomain: nginxDomain, warning: warning);
    if (message == null) return false;
    ScaffoldMessenger.of(this).showSnackBar(
      SnackBar(content: Text(message), backgroundColor: Colors.red),
    );
    return true;
  }
}
