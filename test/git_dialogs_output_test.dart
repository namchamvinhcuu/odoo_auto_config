// Mọi dialog chạy git có in output: mọi dòng của git, kể cả dòng không phải UTF-8, đứng
// trước dòng kết quả. Regression test: dialog không chờ output, nên dòng cuối của git tới
// sau dòng kết quả hoặc mất hẳn. Hai dialog pull request: `support/pr_dialogs_main.dart`.

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/screens/odoo_projects/git_commit_dialog.dart';
import 'package:odoo_auto_config/screens/odoo_projects/git_pull_dialog.dart';
import 'package:odoo_auto_config/screens/odoo_projects/selective_pull_log_dialog.dart';
import 'package:odoo_auto_config/screens/odoo_workspace/git_action_dialog.dart';
import 'package:odoo_auto_config/screens/odoo_workspace/repo_commit_dialog.dart';
import 'package:odoo_auto_config/screens/odoo_workspace/repo_git_pull_dialog.dart';
import 'package:odoo_auto_config/screens/odoo_workspace/repo_info.dart';
import 'package:odoo_auto_config/screens/odoo_workspace/workspace_commit_dialog.dart';
import 'package:odoo_auto_config/screens/other_projects/simple_git_commit_dialog.dart';
import 'package:odoo_auto_config/screens/other_projects/simple_git_pull_dialog.dart';
import 'package:odoo_auto_config/screens/other_projects/simple_git_push_dialog.dart';
import 'package:path/path.dart' as p;

import 'support/folders.dart';
import 'support/git_dialogs.dart';
import 'support/git_remote.dart';
import 'support/widget_io.dart';

void main() {
  RepoInfo info(String path) => RepoInfo(name: 'r', path: path)..branch = 'main';
  Widget action(String name, String path) => GitActionDialog(
      title: 't', repos: [info(path)], action: name, onDone: () {});

  for (final (name, command, dialog, result)
      in <(String, String, Widget Function(String path), String)>[
    (
      'SimpleGitPullDialog',
      'pull',
      (path) => SimpleGitPullDialog(projectName: 'p', projectPath: path),
      '[+] Done!',
    ),
    (
      'RepoGitPullDialog',
      'pull',
      (path) => RepoGitPullDialog(repoName: 'p', repoPath: path),
      '[+] Done!',
    ),
    (
      'SelectivePullLogDialog',
      'pull',
      (path) =>
          SelectivePullLogDialog(title: 't', repos: [(name: 'r', path: path)]),
      '[+] r done',
    ),
    (
      'GitPullDialog',
      'the script',
      (path) => GitPullDialog(
          projectName: 'p',
          projectPath: path,
          scriptPath: p.join(path, 'pull.sh')),
      '[+] Done!',
    ),
    (
      'SimpleGitPushDialog',
      'push',
      (path) => SimpleGitPushDialog(projectName: 'p', projectPath: path),
      '[+] Pushed!',
    ),
    ('GitActionDialog pull', 'pull', (path) => action('pull', path), '[+] r: done'),
    ('GitActionDialog push', 'push', (path) => action('push', path), '[+] r: pushed'),
    (
      'GitActionDialog publish',
      'push',
      (path) => action('publish', path),
      '[+] r: published',
    ),
    (
      'SimpleGitCommitDialog',
      'commit and push',
      (path) => SimpleGitCommitDialog(projectName: 'p', projectPath: path),
      '[+] Push done',
    ),
    (
      'RepoCommitDialog',
      'commit and push',
      (path) => RepoCommitDialog(repoName: 'p', repoPath: path),
      '[+] Push done',
    ),
    (
      'GitCommitDialog',
      'commit and push',
      (path) => GitCommitDialog(
          projectName: 'p', projectPath: p.join(p.dirname(path), 'project')),
      '[+] r: Committed successfully!',
    ),
    (
      'WorkspaceCommitDialog',
      'commit and push',
      (path) => WorkspaceCommitDialog(repos: [info(path)], onDone: () {}),
      '[+] r: committed',
    ),
  ]) {
    testWidgets('$name shows all output before the result', (tester) async {
      await tester.runAsync(() async {
        final repo = await GitRemote.withBranches();
        final commits = command == 'commit and push';
        if (commits) {
          repo.write('dirty', 'mine\n');
          fill(p.join(repo.temp, 'project'), {'addons/.keep': ''});
          Link(p.join(repo.temp, 'project/addons/r')).createSync(repo.root);
        } else {
          // App chạy script này bằng bash, không phải qua git của nó.
          repo.write('pull.sh', 'set -- pull\n${lateOutput('pull')}\n');
        }
        repo.beforeGit(lateOutput(commits ? 'push' : command));

        await openGitDialog(tester, dialog(repo.root));
        if (commits) {
          await tester.enterText(find.byType(TextField), 'message');
          await tester.pump();
          await tester.tap(find.byType(FilledButton));
          await tester.pump();
          await pumpUntil(
              tester,
              'dialog mở khóa',
              () =>
                  tester
                      .widget<IconButton>(
                          find.widgetWithIcon(IconButton, Icons.close))
                      .onPressed !=
                  null);
        }
        final log = gitLog(tester);
        expect(log, containsAllInOrder([lateLine, result]));
      });
    });
  }
}
