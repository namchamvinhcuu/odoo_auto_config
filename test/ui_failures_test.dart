// Failures that the user never saw: the Docker banner that came back, a browser, an editor
// or a file manager that did not open, and a tab that was left while it waited. Regression
// test for D17, A14/C17 and the ignored exit codes. The tests are in
// `support/ui_failures_main.dart` and run in a `flutter test` of their own: the app finds
// the programs through the PATH, which can only be set for a new process.

@TestOn('linux')
library;

import 'package:flutter_test/flutter_test.dart';

import 'support/fake_gh.dart';

void main() {
  for (final (group, rows) in [
    ('banner', 6),
    ('open', 15),
    ('nginx tab', 4),
  ]) {
    test(
        '$group with fake programs',
        () => runWithFakeGh('ui_failures_main.dart',
            group: group, rows: rows, script: 'exit 127'),
        timeout: const Timeout(Duration(minutes: 3)));
  }
}
