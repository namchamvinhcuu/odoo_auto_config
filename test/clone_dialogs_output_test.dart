// Regression test for D19 in the two clone dialogs: a line of git that is not UTF-8
// was an exception, and a clone that was still running was reported as failed.

@TestOn('!windows')
library;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/constants/app_constants.dart';
import 'package:odoo_auto_config/screens/profile/clone_odoo_dialog.dart';
import 'package:odoo_auto_config/widgets/clone_repository_dialog.dart';
import 'package:path/path.dart' as p;

import 'support/fake_folder_picker.dart';
import 'support/git_dialogs.dart';
import 'support/git_remote.dart';
import 'support/git_repo.dart';
import 'support/widget_io.dart';

void main() {
  for (final stream in ['stdout', 'stderr']) {
    /// The fake git prints the line on [stream], then "clones" and fails, so that the
    /// log stays on the screen.
    Future<GitRepo> badGit() async {
      final repo = await GitRepo.create();
      repo.beforeGit('''
[ "\$1" != clone ] || {
  printf 'caf\\351 ok\\n' >&${stream == 'stdout' ? 1 : 2}
  sleep 0.2
  echo 'fatal: the end' >&2
  exit 128
}''');
      return repo;
    }

    Future<void> expectReported(WidgetTester tester) async {
      await pumpUntil(
          tester,
          'result',
          () => gitLog(tester)
              .any((line) => line.startsWith('[ERROR] ')));
      await gitIdle(tester);
      expect(
          gitLog(tester),
          containsAllInOrder([
            'caf\uFFFD ok',
            'fatal: the end',
            '[ERROR] Clone failed with exit code 128',
          ]));
    }

    testWidgets('CloneRepositoryDialog, $stream', (tester) async {
      await tester.runAsync(() async {
        final repo = await badGit();
        await openGitDialog(
            tester, CloneRepositoryDialog(initialBaseDir: repo.temp));
        await tester.enterText(find.widgetWithText(TextField, 'Repository URL'),
            'file://${p.join(repo.temp, 'none.git')}');
        await tester.pump();
        await tester.tap(find.text('Clone Repo'));
        await expectReported(tester);
      });
    });

    testWidgets('CloneOdooDialog, $stream', (tester) async {
      await tester.runAsync(() async {
        final repo = await badGit();
        FilePicker.platform = FakeFolderPicker(repo.temp);
        await openGitDialog(tester,
            CloneOdooDialog(version: OdooVersions.oldest, onCloned: (_) {}));
        await tapAndSettle(tester, find.byIcon(Icons.folder_open));
        await tester.tap(find.widgetWithText(FilledButton, 'Clone Odoo'));
        await expectReported(tester);
      });
    });
  }
}
