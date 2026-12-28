// Installing programs, starting Docker, and the Environment tab. Regression test for D9,
// D13, D14, D19, D21 and D22. The tests are in `support/installers_main.dart` and run in
// a `flutter test` of their own: the app finds the programs through the PATH, which can
// only be set for a new process.

@TestOn('linux')
library;

import 'package:flutter_test/flutter_test.dart';

import 'support/fake_gh.dart';

void main() {
  for (final (group, rows) in [
    ('install', 17),
    ('docker', 16),
    ('environment', 16),
    ('dialog', 4),
  ]) {
    test(
        '$group with fake programs',
        () => runWithFakeGh('installers_main.dart',
            group: group, rows: rows, script: 'exit 127'),
        timeout: const Timeout(Duration(minutes: 3)));
  }
}
