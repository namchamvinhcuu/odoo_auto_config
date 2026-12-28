// Mở các dialog git như app mở chúng. Dùng bên trong `tester.runAsync`, xem `widget_io.dart`.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/constants/app_constants.dart';
import 'package:odoo_auto_config/l10n/app_localizations.dart';
import 'package:odoo_auto_config/widgets/git_branch_dialog.dart';
import 'package:odoo_auto_config/widgets/log_output.dart';

import 'git_remote.dart';
import 'widget_io.dart';

/// App tối thiểu. Chữ nhỏ lại, vì font của test rộng hơn font thật.
Widget gitApp(Widget home, {String locale = 'en'}) => MaterialApp(
      locale: Locale(locale),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: const TextScaler.linear(0.6)),
        child: child!,
      ),
      home: Scaffold(body: home),
    );

void bigScreen(WidgetTester tester) {
  tester.view.physicalSize = const Size(1800, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

/// Mở [dialog] và chờ nó làm xong.
Future<void> openGitDialog(WidgetTester tester, Widget dialog,
    {String locale = 'en'}) async {
  await startGitDialog(tester, dialog, locale: locale);
  await gitIdle(tester);
}

/// Mở [dialog], không chờ.
Future<void> startGitDialog(WidgetTester tester, Widget dialog,
    {String locale = 'en'}) async {
  bigScreen(tester);
  await tester.pumpWidget(gitApp(
      locale: locale,
      Builder(
        builder: (context) => TextButton(
          onPressed: () =>
              AppDialog.show<void>(context: context, builder: (_) => dialog),
          child: const Text('open'),
        ),
      )));
  await tester.tap(find.text('open'));
}

/// Đóng dialog đang mở bằng nút của nó, tức là nó không còn khóa.
Future<void> closeGitDialog(WidgetTester tester) async {
  await tapAndSettle(tester, find.byTooltip('Close'));
  expect(find.byType(AlertDialog), findsNothing);
}

/// Màn hình có dialog biến mất khi [git] của nó còn đang chạy. [meanwhile] rồi mới tới
/// phần còn lại của git; sau đó dialog không được đụng tới màn hình nữa.
Future<void> dropGitDialog(WidgetTester tester, HeldGit git,
    {void Function()? meanwhile}) async {
  await pumpUntil(tester, 'git bắt đầu', () => git.reached);
  await tester.pumpWidget(const SizedBox());
  meanwhile?.call();
  git.release();
  // Đủ để dialog làm nốt, và để lỗi của nó tới được test.
  await Future<void>.delayed(const Duration(milliseconds: 700));
  await tester.pump();
  expect(tester.takeException(), isNull);
}

/// Chờ tới khi không dialog nào còn bận.
Future<void> gitIdle(WidgetTester tester) async {
  await tester.pump();
  await pumpUntil(
      tester,
      'dialog xong việc',
      () =>
          find.byType(LinearProgressIndicator).evaluate().isEmpty &&
          find.byType(CircularProgressIndicator).evaluate().isEmpty);
}

/// Mọi dòng log đang hiện, không có mã màu.
List<String> gitLog(WidgetTester tester) => [
      for (final log in tester.widgetList<LogOutput>(find.byType(LogOutput)))
        for (final line in log.lines)
          line.replaceAll(RegExp('\x1B\\[[0-9;]*m'), ''),
    ];

/// Nhánh mà dialog Git Branches nói là đang đứng.
String shownBranch(WidgetTester tester) {
  final chip = find.descendant(
      of: find.byType(GitBranchDialog),
      matching: find.ancestor(
          of: find.byIcon(Icons.check_circle), matching: find.byType(Chip)));
  return (tester.widget<Chip>(chip.first).label as Text).data!;
}

/// Nút có [tooltip] ở dòng của nhánh local [branch].
Finder branchButton(String branch, String tooltip) => find.descendant(
    of: find
        .ancestor(of: find.text(branch), matching: find.byType(InkWell))
        .first,
    matching: find.byTooltip(tooltip));

/// Bấm một nút, chờ dialog mới mở hết.
Future<void> tapAndSettle(WidgetTester tester, Finder button) async {
  await tester.tap(button);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

/// Dialog Git Branches đóng được, tức là nó không còn khóa. Đóng luôn.
Future<void> closeBranchDialog(WidgetTester tester) async {
  await tapAndSettle(
      tester,
      find.descendant(
          of: find.byType(GitBranchDialog),
          matching: find.widgetWithIcon(IconButton, Icons.close)));
  expect(find.byType(GitBranchDialog), findsNothing);
}

/// Dòng kết quả có [text] trong dialog Git Branches là lỗi (đỏ), không phải tin
/// thành công (xanh).
bool shownAsError(WidgetTester tester, String text) =>
    switch (tester.widget<Text>(find.textContaining(text)).style?.color) {
      Colors.red => true,
      Colors.green => false,
      final other => fail('Màu lạ: $other'),
    };
