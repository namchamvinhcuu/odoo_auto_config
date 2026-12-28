// Regression test for A14: the user closes a dialog while the file dialog of the system,
// opened from it, is still there. The answer then went to a controller or a state that was
// gone. The system dialog is a fake.

@TestOn('!windows')
library;

import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/screens/profile/profile_dialog.dart';
import 'package:odoo_auto_config/widgets/directory_picker_field.dart';

import 'support/fake_folder_picker.dart';
import 'support/git_dialogs.dart';

void main() {
  late List<String> changes;

  setUp(() => changes = []);

  for (final (name, icon, widget) in <(String, IconData, Widget Function())>[
    (
      'DirectoryPickerField',
      Icons.folder_open,
      () => DirectoryPickerField(label: 'x', value: '', onChanged: changes.add),
    ),
    (
      'ProfileDialog, odoo-bin',
      Icons.file_open,
      () => const ProfileDialog(venvs: []),
    ),
    (
      'ProfileDialog, source folder',
      Icons.folder_open,
      () => const ProfileDialog(venvs: []),
    ),
  ]) {
    for (final closed in [false, true]) {
      testWidgets(
          '$name ${closed ? 'closed while choosing' : 'shows what was chosen'}',
          (tester) async {
        final picker = FakeFolderPicker('/chosen', hold: Completer());
        FilePicker.platform = picker;
        bigScreen(tester);
        await tester.pumpWidget(gitApp(widget()));
        await tester.tap(find.byIcon(icon).first);
        await tester.pump();
        expect(picker.asked, isTrue);

        if (closed) await tester.pumpWidget(const SizedBox());
        picker.hold!.complete();
        await tester.pump();
        await tester.pump();

        expect(tester.takeException(), isNull);
        expect(find.text('/chosen'), closed ? findsNothing : findsOneWidget);
        expect(changes,
            [if (!closed && name == 'DirectoryPickerField') '/chosen']);
      });
    }
  }
}
