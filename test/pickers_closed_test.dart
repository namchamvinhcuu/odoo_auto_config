// Regression test for A14: the user closes a dialog while the file dialog of the system,
// opened from it, is still there. The answer then went to a controller or a state that was
// gone. The system dialog and mkcert are fakes, and the config of the app is in a
// temporary folder.

@TestOn('!windows')
library;

import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/models/command_result.dart';
import 'package:odoo_auto_config/screens/odoo_projects/import_project_dialog.dart';
import 'package:odoo_auto_config/screens/other_projects/import_workspace_dialog.dart';
import 'package:odoo_auto_config/screens/profile/clone_odoo_dialog.dart';
import 'package:odoo_auto_config/screens/profile/profile_dialog.dart';
import 'package:odoo_auto_config/screens/settings/nginx_init_dialog.dart';
import 'package:odoo_auto_config/screens/settings/pg_setup_dialog.dart';
import 'package:odoo_auto_config/screens/vscode_config_screen.dart';
import 'package:odoo_auto_config/services/nginx_service.dart';
import 'package:odoo_auto_config/widgets/directory_picker_field.dart';
import 'package:path/path.dart' as p;

import 'support/fake_folder_picker.dart';
import 'support/folders.dart';
import 'support/git_dialogs.dart';
import 'support/mapped_config_io.dart';
import 'support/redirect_config_io.dart';
import 'support/widget_io.dart';

void main() {
  late List<String> changes;
  late String chosen;

  setUp(() async {
    changes = [];
    final created = await Directory.systemTemp.createTemp('oac_pickers_');
    addTearDown(() => created.delete(recursive: true));
    final temp = await created.resolveSymbolicLinks();
    chosen = p.join(temp, 'chosen');
    fill(temp, {configFileName: '{}', 'chosen/README': ''});
    // Where the app looks for mkcert on macOS.
    IOOverrides.global = MappedConfigIO(temp, {
      for (final bin in ['/opt/homebrew/bin', '/usr/local/bin'])
        '$bin/mkcert': 'no-mkcert',
    })
      ..checkRedirected();
    addTearDown(() => IOOverrides.global = null);
    final original = NginxService.runCommand;
    addTearDown(() => NginxService.runCommand = original);
    NginxService.runCommand = (_, __) async =>
        const CommandResult(exitCode: 0, stdout: '', stderr: '');
  });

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
    (
      'NginxInitDialog',
      Icons.folder_open,
      () => NginxInitDialog(onCreated: (_, __) {}),
    ),
    (
      'PgSetupDialog',
      Icons.folder_open,
      () => PgSetupDialog(onCreated: () {}),
    ),
    (
      'CloneOdooDialog',
      Icons.folder_open,
      () => CloneOdooDialog(version: 17, onCloned: (_) {}),
    ),
    (
      'VscodeConfigScreen, odoo-bin',
      Icons.file_open,
      () => const VscodeConfigScreen(),
    ),
    (
      'ImportProjectDialog',
      Icons.folder_open,
      () => const ImportProjectDialog(),
    ),
    (
      'ImportWorkspaceDialog',
      Icons.folder_open,
      () => const ImportWorkspaceDialog(),
    ),
  ]) {
    for (final closed in [false, true]) {
      testWidgets(
          '$name ${closed ? 'closed while choosing' : 'shows what was chosen'}',
          (tester) async {
        bigScreen(tester);
        // Some of them read the config first, which needs real I/O.
        await tester.runAsync(() async {
          final picker = FakeFolderPicker(chosen, hold: Completer());
          FilePicker.platform = picker;
          await tester.pumpWidget(gitApp(widget()));
          await pumpUntil(tester, 'the button of the picker',
              () => find.byIcon(icon).evaluate().isNotEmpty);
          if (name == 'ImportProjectDialog') {
            // It still reads the config, which must end before the redirection does.
            await pumpUntil(tester, 'the suggested port',
                () => find.text('8069').evaluate().isNotEmpty);
          }
          await tester.tap(find.byIcon(icon).first);
          await tester.pump();
          expect(picker.asked, isTrue);

          if (closed) await tester.pumpWidget(const SizedBox());
          picker.hold!.complete();
          await pumpEventQueue();
          await tester.pump();
        });

        expect(tester.takeException(), isNull);
        expect(find.text(chosen), closed ? findsNothing : findsOneWidget);
        expect(changes,
            [if (!closed && name == 'DirectoryPickerField') chosen]);
      });
    }
  }
}
