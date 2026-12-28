import 'package:odoo_auto_config/l10n/app_localizations.dart';
import 'package:odoo_auto_config/services/git_branch_service.dart';

/// What to show the user when a git action threw [error].
String gitErrorText(AppLocalizations l10n, Object error) {
  if (error is! HeadProblem) return error.toString();
  return switch (error.kind) {
    HeadProblemKind.otherBranch =>
      l10n.gitHeadOtherBranch(error.actual, error.expected),
    HeadProblemKind.detached => l10n.gitHeadDetached,
    HeadProblemKind.busy => l10n.gitPullRebaseRefused,
  };
}
