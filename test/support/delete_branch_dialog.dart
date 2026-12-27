// Xóa nhánh `work` trong dialog Git Branches như người dùng làm.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/widgets/git_branch_dialog.dart';

import 'git_dialogs.dart';
import 'git_repo.dart';

Future<void> openBranches(WidgetTester tester, GitRepo repo) => openGitDialog(
    tester,
    GitBranchDialog(
      path: repo.root,
      displayName: 'fixture',
      currentBranch: 'main',
      branchColor: (_) => Colors.blue,
      onChanged: (_) {},
      pullDialogBuilder: (name, path, {targetBranch}) =>
          const SizedBox.shrink(),
      commitDialogBuilder: (name, path) => const SizedBox.shrink(),
      prDialogBuilder: (name, path, branch) => const SizedBox.shrink(),
      pruneDialogBuilder: (branches) => const SizedBox.shrink(),
    ));

/// Bấm xóa [branch] và chờ kết quả, hoặc chờ [forceQuestion].
Future<void> deleteWork(WidgetTester tester,
    {required bool onOrigin, String branch = 'work'}) async {
  await tapAndSettle(tester, branchButton(branch, 'Delete branch'));
  if (onOrigin) await tapAndSettle(tester, find.text('Also delete on remote'));
  await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
  await gitIdle(tester);
  await tester.pump(const Duration(milliseconds: 400));
}

/// Câu hỏi trước khi xóa thứ có thể mất.
final forceQuestion = find.ancestor(
    of: find.text('Force Delete?'), matching: find.byType(AlertDialog));

String questionText(WidgetTester tester) => tester
    .widget<Text>(find.descendant(
        of: find.descendant(
            of: forceQuestion,
            matching: find.byWidgetPredicate(
                (w) => w is SizedBox && w.child is Text)),
        matching: find.byType(Text)))
    .data!;

/// Trả lời [forceQuestion]: xóa, hoặc đóng nó.
Future<void> answer(WidgetTester tester, {required bool force}) async {
  await tester.tap(force
      ? find.widgetWithText(FilledButton, 'Force Delete')
      : find.descendant(of: forceQuestion, matching: find.byIcon(Icons.close)));
  await gitIdle(tester);
  await tester.pump(const Duration(milliseconds: 400));
  expect(forceQuestion, findsNothing);
}
