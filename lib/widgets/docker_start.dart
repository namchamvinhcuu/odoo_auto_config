import 'package:flutter/material.dart';
import 'package:odoo_auto_config/l10n/app_localizations.dart';
import 'package:odoo_auto_config/l10n/l10n_extension.dart';
import 'package:odoo_auto_config/services/docker_install_service.dart';

/// Why Docker cannot be used after a start, null when it runs.
String? dockerStartProblem(AppLocalizations l10n, DockerStart start) =>
    switch (start.result) {
      DockerStartResult.running => null,
      DockerStartResult.denied =>
        l10n.dockerStartDenied(r'sudo usermod -aG docker $USER'),
      DockerStartResult.failed => l10n.dockerStartFailed(start.detail),
      DockerStartResult.noAnswer => l10n.dockerStartNoAnswer,
    };

/// Runs [start] and shows a problem, also when the user has left the screen.
Future<void> startDockerAndReport(
  BuildContext context,
  Future<DockerStart> Function() start,
) async {
  final messenger = ScaffoldMessenger.of(context);
  final l10n = context.l10n;
  final problem = dockerStartProblem(l10n, await start());
  if (problem == null || !messenger.mounted) return;
  messenger.showSnackBar(SnackBar(
    content: SelectableText(problem),
    duration: const Duration(seconds: 15),
    showCloseIcon: true,
  ));
}
