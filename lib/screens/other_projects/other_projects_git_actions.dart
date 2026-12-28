import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import 'package:odoo_auto_config/constants/app_constants.dart';
import 'package:odoo_auto_config/l10n/l10n_extension.dart';
import 'package:odoo_auto_config/models/workspace_info.dart';
import 'package:odoo_auto_config/providers/other_projects_provider.dart';
import 'package:odoo_auto_config/screens/odoo_projects/selective_pull_log_dialog.dart';
import 'other_projects_styles.dart';
import 'simple_git_commit_dialog.dart';
import 'simple_git_pull_dialog.dart';
import 'simple_git_push_dialog.dart';
import 'switch_branch_dialog.dart';

/// Git dialogs of the Other Projects screen; each refreshes the branch status
/// when it closes.
mixin OtherProjectsGitActions<T extends ConsumerStatefulWidget>
    on ConsumerState<T> {
  void switchBranch(WorkspaceInfo ws) {
    final branches =
        ref.read(otherProjectsProvider).valueOrNull?.branches ?? {};
    AppDialog.show(
      context: context,
      builder: (ctx) => SwitchBranchDialog(
        projectPath: ws.path,
        currentBranch: branches[ws.path] ?? '',
        branchColor: branchColor,
        onSwitched: (branch) {
          ref.read(otherProjectsProvider.notifier).loadBranchStatus(ws.path);
        },
      ),
    ).then((_) {
      if (mounted) {
        ref.read(otherProjectsProvider.notifier).loadBranchStatus(ws.path);
      }
    });
  }

  void runGitPull(WorkspaceInfo ws) {
    // Check if .git exists
    final gitDir = Directory(p.join(ws.path, '.git'));
    if (!gitDir.existsSync()) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(context.l10n.gitPullNotARepo)));
      return;
    }
    AppDialog.show(
      context: context,
      builder: (ctx) =>
          SimpleGitPullDialog(projectName: ws.name, projectPath: ws.path),
    ).then((_) {
      if (mounted) {
        ref.read(otherProjectsProvider.notifier).loadBranchStatus(ws.path);
      }
    });
  }

  void pullAll(List<WorkspaceInfo> targets) {
    AppDialog.show(
      context: context,
      builder: (ctx) => SelectivePullLogDialog(
        title: ctx.l10n.pullAllProjectsTitle(targets.length),
        repos: [for (final ws in targets) (name: ws.name, path: ws.path)],
      ),
    ).then((_) {
      if (!mounted) return;
      final notifier = ref.read(otherProjectsProvider.notifier);
      for (final ws in targets) {
        notifier.loadBranchStatus(ws.path);
      }
    });
  }

  void runGitCommit(WorkspaceInfo ws) {
    final gitDir = Directory(p.join(ws.path, '.git'));
    if (!gitDir.existsSync()) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(context.l10n.gitPullNotARepo)));
      return;
    }
    AppDialog.show(
      context: context,
      builder: (ctx) =>
          SimpleGitCommitDialog(projectName: ws.name, projectPath: ws.path),
    ).then((_) {
      if (mounted) {
        ref.read(otherProjectsProvider.notifier).loadBranchStatus(ws.path);
      }
    });
  }

  void runGitPush(WorkspaceInfo ws) {
    final gitDir = Directory(p.join(ws.path, '.git'));
    if (!gitDir.existsSync()) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(context.l10n.gitPullNotARepo)));
      return;
    }
    final branch =
        ref.read(otherProjectsProvider).valueOrNull?.branches[ws.path] ?? '';
    AppDialog.show(
      context: context,
      builder: (ctx) => SimpleGitPushDialog(
        projectName: ws.name,
        projectPath: ws.path,
        currentBranch: branch,
      ),
    ).then((_) {
      if (mounted) {
        ref.read(otherProjectsProvider.notifier).loadBranchStatus(ws.path);
      }
    });
  }

  /// Publish a branch that has no upstream yet (Push would fail there).
  void runGitPublish(WorkspaceInfo ws) {
    final gitDir = Directory(p.join(ws.path, '.git'));
    if (!gitDir.existsSync()) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(context.l10n.gitPullNotARepo)));
      return;
    }
    final branch =
        ref.read(otherProjectsProvider).valueOrNull?.branches[ws.path] ?? '';
    if (branch.isEmpty) return;
    AppDialog.show(
      context: context,
      builder: (ctx) => SimpleGitPushDialog(
        projectName: ws.name,
        projectPath: ws.path,
        publishBranch: branch,
      ),
    ).then((_) {
      if (mounted) {
        ref.read(otherProjectsProvider.notifier).loadBranchStatus(ws.path);
      }
    });
  }
}
