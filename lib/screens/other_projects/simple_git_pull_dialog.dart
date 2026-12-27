import 'dart:convert';

import 'package:flutter/material.dart';

import 'package:odoo_auto_config/constants/app_constants.dart';
import 'package:odoo_auto_config/l10n/l10n_extension.dart';
import 'package:odoo_auto_config/services/git_branch_service.dart';
import 'package:odoo_auto_config/services/git_process.dart';
import 'package:odoo_auto_config/services/git_pull_rebase_service.dart';
import 'package:odoo_auto_config/widgets/log_output.dart';
import 'package:odoo_auto_config/widgets/pull_rebase_log.dart';

class SimpleGitPullDialog extends StatefulWidget {
  final String projectName;
  final String projectPath;
  final String? targetBranch; // pull another branch without switching

  const SimpleGitPullDialog({
    super.key,
    required this.projectName,
    required this.projectPath,
    this.targetBranch,
  });

  @override
  State<SimpleGitPullDialog> createState() => _SimpleGitPullDialogState();
}

class _SimpleGitPullDialogState extends State<SimpleGitPullDialog> {
  final List<String> _logLines = [];
  final _scrollController = ScrollController();
  bool _running = false;
  bool _canPullRebase = false;

  @override
  void initState() {
    super.initState();
    _run();
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _addLine(String line) {
    if (line.contains('\r')) line = line.split('\r').last;
    if (line.trim().isEmpty) return;
    setState(() => _logLines.add(line));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _run() async {
    setState(() => _running = true);
    if (mounted) context.setDialogRunning(true);
    try {
      if (widget.targetBranch != null) {
        await _runPullOtherBranch();
      } else {
        await _runPullCurrent();
      }
    } catch (e) {
      if (mounted) _addLine('\x1B[0;31m[-] $e\x1B[0m');
    }
    if (mounted) {
      setState(() => _running = false);
      context.setDialogRunning(false);
    }
  }

  Future<void> _runPullCurrent() async {
    final process = await startGit(['pull'], workingDir: widget.projectPath);
    process.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((line) {
          if (mounted) _addLine(line);
        });
    process.stderr
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((line) {
          if (mounted) _addLine(line);
        });
    final exitCode = await process.exitCode;
    if (!mounted) return;
    if (exitCode == 0) {
      _addLine('\x1B[0;32m[+] ${context.l10n.gitPullDone}\x1B[0m');
      return;
    }
    _addLine(
      '\x1B[0;31m[-] ${context.l10n.gitPullFailed(exitCode)}\x1B[0m',
    );
    final canRebase =
        await GitPullRebaseService.canOfferPullRebase(widget.projectPath);
    if (!mounted || !canRebase) return;
    _addLine('\x1B[0;33m[!] ${context.l10n.gitDivergedHint}\x1B[0m');
    setState(() => _canPullRebase = true);
  }

  Future<void> _pullRebase() async {
    setState(() {
      _canPullRebase = false;
      _running = true;
    });
    context.setDialogRunning(true);
    try {
      _addLine('\x1B[0;33m[~] git pull --rebase --autostash\x1B[0m');
      final result = await GitPullRebaseService.pullRebase(
        widget.projectPath,
        onOutput: (line) {
          if (mounted) _addLine(line);
        },
      );
      if (mounted) _addLine(pullRebaseResultLine(context.l10n, result));
    } catch (e) {
      if (mounted) _addLine('\x1B[0;31m[-] $e\x1B[0m');
    }
    if (mounted) {
      setState(() => _running = false);
      context.setDialogRunning(false);
    }
  }

  Future<void> _runPullOtherBranch() async {
    final exitCode = await GitBranchService.fastForwardBranch(
      widget.projectPath,
      widget.targetBranch!,
      onOutput: (line) {
        if (mounted) _addLine(line);
      },
    );
    if (!mounted) return;
    _addLine(
      exitCode == 0
          ? '\x1B[0;32m[+] ${context.l10n.gitPullDone}\x1B[0m'
          : '\x1B[0;31m[-] ${context.l10n.gitPullFailed(exitCode)}\x1B[0m',
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Row(
        children: [
          Expanded(
            child: Text(
              widget.targetBranch != null
                  ? 'Pull ${widget.targetBranch} — ${widget.projectName}'
                  : context.l10n.gitPullTitle(widget.projectName),
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          AppDialog.closeButton(context),
        ],
      ),
      content: SizedBox(
        width: AppDialog.widthLg,
        child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: AppDialog.contentMaxHeight(context),
            ),
            child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_running)
                const Padding(
                  padding: EdgeInsets.only(bottom: AppSpacing.md),
                  child: LinearProgressIndicator(),
                ),
              LogOutput(
                lines: _logLines,
                height: AppDialog.logHeightLg,
                ansiColors: true,
                scrollController: _scrollController,
              ),
              if (_canPullRebase)
                Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.md),
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: FilledButton.tonalIcon(
                      onPressed: _pullRebase,
                      icon: const Icon(Icons.call_merge),
                      label: Text(context.l10n.gitPullRebase),
                    ),
                  ),
                ),
          ],
          ),
        ),
        ),
      ),
    );
  }
}
