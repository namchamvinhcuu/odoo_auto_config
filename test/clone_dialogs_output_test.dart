// Regression test for D19 in the two clone dialogs: a line of git that is not UTF-8
// was an exception, and a clone that was still running was reported as failed.

@TestOn('!windows')
library;

import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/constants/app_constants.dart';
import 'package:odoo_auto_config/screens/profile/clone_odoo_dialog.dart';
import 'package:odoo_auto_config/widgets/clone_repository_dialog.dart';
import 'package:odoo_auto_config/widgets/log_output.dart';
import 'package:path/path.dart' as p;

import 'support/fake_folder_picker.dart';
import 'support/git_dialogs.dart';
import 'support/git_remote.dart';
import 'support/git_repo.dart';
import 'support/widget_io.dart';

void main() {
  /// In CloneRepositoryDialog: `git clone` prints with [output] (`sh`), then fails.
  Future<void> cloneFails(WidgetTester tester, String output) async {
    final repo = await GitRepo.create();
    repo.beforeGit('[ "\$1" != clone ] || {\n$output\nexit 128\n}');
    await openGitDialog(
        tester, CloneRepositoryDialog(initialBaseDir: repo.temp));
    await tester.enterText(find.widgetWithText(TextField, 'Repository URL'),
        'https://host.test/r.git');
    await tester.pump();
    await tester.tap(find.text('Clone Repo'));
    await pumpUntil(
        tester,
        'result',
        () => gitLog(tester)
            .contains('[ERROR] Clone failed with exit code 128'));
  }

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

    // An older version stored the token in the URL, and git repeats that one.
    for (final (how, pause) in [('', ''), (' that comes in two parts', 'sleep 0.5')]) {
      testWidgets('CloneRepositoryDialog hides a token in $stream$how',
          (tester) async {
        await tester.runAsync(() async {
          await cloneFails(tester, '''
exec >&${stream == 'stdout' ? 1 : 2}
printf %s "fatal: unable to access 'https://me:s3c"
$pause
echo "ret@host.test/r.git/': 403"''');
          expect(
              gitLog(tester),
              contains(
                  "fatal: unable to access 'https://host.test/r.git/': 403"));
          for (final part in ['me:', 's3c', 'ret@']) {
            expect(gitLog(tester).join('\n'), isNot(contains(part)));
          }
        });
      });
    }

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

  testWidgets('a failed clone repeats the coloured errors of git, not its progress',
      (tester) async {
    await tester.runAsync(() async {
      await cloneFails(tester, r'''
printf '\033[32mReceiving objects:  50%% (1/2)\033[0m\r' >&2
printf '\033[31mfatal: early EOF\033[0m\n' >&2''');
      expect(gitLog(tester).where((line) => line.startsWith('[ERROR]')), [
        '[ERROR] fatal: early EOF',
        '[ERROR] Clone failed with exit code 128',
      ]);
    });
  });

  // Regression test: each step of the progress was a line of its own, and hundreds of
  // them pushed the error out of sight.
  testWidgets('the progress of a clone does not hide why it failed',
      (tester) async {
    await tester.runAsync(() async {
      await cloneFails(tester, r'''
exec >&2
for phase in 'remote: Counting objects' 'remote: Compressing objects' 'Receiving objects'; do
  i=0
  while [ $i -lt 60 ]; do printf '%s: %3d%% (%d/60)\r' "$phase" $i $i; i=$((i+1)); done
  [ "$phase" = 'Receiving objects' ] || printf '%s: 100%% (60/60), done.\n' "$phase"
done
printf '\nfatal: early EOF\n' ''');
      expect(gitLog(tester).skip(2), [
        'remote: Counting objects: 100% (60/60), done.',
        'remote: Compressing objects: 100% (60/60), done.',
        'Receiving objects:  59% (59/60)',
        'fatal: early EOF',
        '[ERROR] Clone failed with exit code 128',
      ]);

      // Visible without scrolling.
      final log = tester.getRect(find.byType(LogOutput));
      for (final line in gitLog(tester).reversed.take(2)) {
        final shown = tester.getRect(find.text(line));
        expect(log.expandToInclude(shown), log, reason: line);
      }
    });
  });

  testWidgets('only a step of the same phase replaces a line of the log',
      (tester) async {
    await tester.runAsync(() async {
      await cloneFails(tester, r'''
exec >&2
printf 'Receiving objects:  10%% (1/10)\r'
printf 'Receiving objects: 100%% (10/10), done.\n'
printf 'Resolving deltas:   0%% (0/2)\r'
printf 'Resolving deltas:  50%% (1/2)\r'
echo 'warning: the disk is 90% full'
echo 'warning: the disk is 90% full'
echo 'warning: the disk is 91% full'
printf 'Resolving deltas: 100%% (2/2), done.\n'
echo 'error: bad object'
echo 'error: bad object' ''');
      expect(gitLog(tester).skip(2), [
        'Receiving objects: 100% (10/10), done.',
        'Resolving deltas:  50% (1/2)',
        'warning: the disk is 90% full',
        'warning: the disk is 90% full',
        'warning: the disk is 91% full',
        'Resolving deltas: 100% (2/2), done.',
        'error: bad object',
        'error: bad object',
        '[ERROR] Clone failed with exit code 128',
      ]);
    });
  });

  // Regression test for A14.
  testWidgets('CloneRepositoryDialog closed while a folder is chosen',
      (tester) async {
    final picker = FakeFolderPicker('/chosen', hold: Completer());
    FilePicker.platform = picker;
    await tester.runAsync(() async {
      await openGitDialog(tester, const CloneRepositoryDialog());
      await tapAndSettle(tester, find.byIcon(Icons.folder_open));
      expect(picker.asked, isTrue);
      await closeGitDialog(tester);
      picker.hold!.complete();
      await Future<void>.delayed(const Duration(milliseconds: 100));
      await tester.pump();
    });
    expect(tester.takeException(), isNull);
  });
}
