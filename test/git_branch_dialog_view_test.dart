// "View on GitHub" waits for git and for the browser. When it failed while the dialog was
// switching branches, it also ended the lock of that switch: the dialog could be closed,
// and a second git action started, in the middle of the first.
//
// Git is a script in front of the real one, and the browser is never reached.

@TestOn('!windows')
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/widgets/git_branch_dialog.dart';
import 'package:path/path.dart' as p;

import 'support/folders.dart';
import 'support/git_dialogs.dart';
import 'support/git_remote.dart';
import 'support/widget_io.dart';

void main() {
  testWidgets('View on GitHub that fails during a switch leaves the lock alone',
      (tester) async {
    await tester.runAsync(() async {
      final repo = await GitRemote.withBranches();
      bool has(String name) => File(p.join(repo.temp, name)).existsSync();
      final changes = <String>[];
      await openGitDialog(
          tester,
          GitBranchDialog(
            path: repo.root,
            displayName: 'fixture',
            currentBranch: 'main',
            branchColor: (_) => Colors.blue,
            onChanged: changes.add,
            pullDialogBuilder: (name, path, {targetBranch}) => const SizedBox(),
            commitDialogBuilder: (name, path) => const SizedBox(),
            prDialogBuilder: (name, path, branch) => const SizedBox(),
            pruneDialogBuilder: (branches) => const SizedBox(),
          ));

      // The address of the remote is not UTF-8, so reading it throws.
      repo.beforeGit('''
wait_for() {
  : > "${repo.temp}/\$1-reached"
  while [ -d '${repo.temp}' ] && [ ! -e "${repo.temp}/\$1-go" ]; do sleep 0.02; done
}
case "\$1 \$2" in
  "remote get-url") wait_for view; printf '\\377'; exit 0 ;;
  *) wait_for switch ;;
esac''');
      await tester.tap(find.text('View on GitHub'));
      await pumpUntil(tester, 'the address', () => has('view-reached'));
      await tester.tap(find.text('dev').first);
      await pumpUntil(tester, 'the switch', () => has('switch-reached'));

      final close = find.descendant(
          of: find.byType(GitBranchDialog),
          matching: find.widgetWithIcon(IconButton, Icons.close));
      final view = find.ancestor(
          of: find.text('View on GitHub'),
          matching: find.bySubtype<ButtonStyleButton>());
      void expectLocked() {
        expect(tester.widget<IconButton>(close).onPressed, isNull);
        expect(tester.widget<ButtonStyleButton>(view).enabled, isFalse);
      }

      expectLocked();
      fill(repo.temp, {'view-go': ''});
      await pumpUntil(tester, 'the message',
          () => find.textContaining('FormatException').evaluate().isNotEmpty);
      expect(shownAsError(tester, 'FormatException'), isTrue);
      expectLocked();
      expect(changes, isEmpty);

      fill(repo.temp, {'switch-go': ''});
      await pumpUntil(tester, 'the end of the switch', () => changes.isNotEmpty);
      await gitIdle(tester);
      expect(changes, ['dev']);
      await closeBranchDialog(tester);
    });
    expect(tester.takeException(), isNull);
  });
}
