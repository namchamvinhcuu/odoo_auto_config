// Regression test: `LogOutput` never went to its last line when the caller adds to one
// list and passes it again, as nearly all do. The error at the end of a long install log
// was out of sight. A real dialog is in `support/installers_main.dart`.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/widgets/log_output.dart';

import 'support/git_dialogs.dart';

void main() {
  late List<String> lines;

  setUp(() => lines = []);

  void add(int count) => lines.addAll(
      [for (var i = 0; i < count; i++) 'line ${lines.length + i + 1}']);

  Future<void> show(WidgetTester tester,
      {bool newList = false, ScrollController? controller}) async {
    await tester.pumpWidget(gitApp(LogOutput(
      lines: newList ? [...lines] : lines,
      height: 200,
      scrollController: controller,
    )));
    await tester.pumpAndSettle();
  }

  ScrollPosition position(WidgetTester tester) => tester
      .state<ScrollableState>(find.descendant(
          of: find.byType(LogOutput), matching: find.byType(Scrollable)))
      .position;

  void expectAtEnd(WidgetTester tester) {
    expect(position(tester).maxScrollExtent, greaterThan(0));
    expect(position(tester).pixels, position(tester).maxScrollExtent);
    final box = tester.getRect(find.byType(LogOutput));
    final last = tester.getRect(find.text(lines.last));
    expect(last.top, greaterThanOrEqualTo(box.top));
    expect(last.bottom, lessThanOrEqualTo(box.bottom));
  }

  for (final newList in [false, true]) {
    final how = newList ? 'a new list per build' : 'one list';

    testWidgets('new lines are in sight, with $how', (tester) async {
      await show(tester, newList: newList);
      for (final count in [1, 60, 1]) {
        add(count);
        await show(tester, newList: newList);
      }
      expectAtEnd(tester);
    });

    testWidgets('new lines are in sight after the log was cleared, with $how',
        (tester) async {
      add(1);
      await show(tester, newList: newList);
      add(100);
      await show(tester, newList: newList);

      lines.clear();
      await show(tester, newList: newList);
      // Fewer than before.
      for (final count in [1, 60]) {
        add(count);
        await show(tester, newList: newList);
      }
      expectAtEnd(tester);
    });

    testWidgets('a rebuild without new lines stays where the user is, with $how',
        (tester) async {
      // All there at the start, as when the user comes back to a tab.
      add(60);
      await show(tester, newList: newList);
      position(tester).jumpTo(30);

      await show(tester, newList: newList);

      expect(position(tester).pixels, 30);
    });

    testWidgets('a caller with a controller scrolls by itself, with $how',
        (tester) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      add(60);
      await show(tester, newList: newList, controller: controller);
      controller.jumpTo(30);

      add(1);
      await show(tester, newList: newList, controller: controller);

      expect(controller.position.maxScrollExtent, greaterThan(30));
      expect(controller.offset, 30);
    });
  }
}
