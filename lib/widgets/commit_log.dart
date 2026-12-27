import 'package:odoo_auto_config/l10n/app_localizations.dart';
import 'package:odoo_auto_config/services/git_commit_service.dart';

/// ANSI log lines describing [outcome], shared by every commit dialog.
List<String> commitResultLines(AppLocalizations l10n, CommitOutcome outcome) {
  final files = outcome.files.join(', ');
  final failure = switch (outcome.refusal) {
    CommitRefusal.conflicts => l10n.gitCommitConflicts(files),
    CommitRefusal.partialMerge => l10n.gitCommitPartialMerge(files),
    CommitRefusal.blocked => l10n.gitCommitBlocked(files),
    CommitRefusal.outdated => l10n.gitCommitOutdated(files),
    CommitRefusal.nothing => l10n.gitCommitNoChanges,
    null when outcome.exitCode != 0 => l10n.gitCommitFailed(outcome.exitCode),
    null => null,
  };
  return [
    for (final path in outcome.nestedRepos)
      '\x1B[0;33m[!] ${l10n.gitCommitNestedRepo(path)}\x1B[0m',
    failure == null
        ? '\x1B[0;32m[+] ${l10n.gitCommitDone}\x1B[0m'
        : '\x1B[0;31m[-] $failure\x1B[0m',
    if (outcome.leftOut.isNotEmpty)
      '\x1B[0;33m[!] ${l10n.gitCommitLeftOut(outcome.leftOut.join(', '))}\x1B[0m',
  ];
}
