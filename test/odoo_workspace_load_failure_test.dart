// Regression test for A14: when the status of one repo could not be read, the workspace
// dialog stayed in "loading more", and the other repos never got a status.
//
// Git is a script, the project is in a temp folder.

@TestOn('!windows')
library;

import 'dart:convert';
import 'dart:io' show IOOverrides;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/screens/odoo_workspace/odoo_workspace_dialog.dart';
import 'package:odoo_auto_config/services/git_service.dart';
import 'package:path/path.dart' as p;

import 'support/folders.dart';
import 'support/git_dialogs.dart';
import 'support/redirect_config_io.dart';
import 'support/update_home.dart' show shows, tempFolder;
import 'support/widget_io.dart';

void main() {
  testWidgets('the next scroll loads the repos after a load that failed',
      (tester) async {
    final temp = tempFolder('workspace_load_');
    final project = p.join(temp, 'project');
    // More than fit on the screen, and more than one batch of 8.
    final names = [
      for (var i = 10; i < 50; i++) p.join('addons', 'repo$i'),
    ];
    fill(temp, {
      for (final name in names) 'project/$name/.git/HEAD': '',
      configFileName: jsonEncode({
        'settings': {'workspaceRepos_$project': names},
      }),
    });
    // Until `works` exists: not UTF-8, so reading the output of git throws.
    final git = writeScript(p.join(temp, 'git'), '''
[ -e '$temp/works' ] || { printf '\\377'; exit 0; }
case "\$1" in
  rev-parse) echo "\$(basename "\$PWD")-branch" ;;
  status) ;;
  *) exit 1 ;;
esac''');
    GitService.debugOverrideCachedGitPath(git);
    addTearDown(() => GitService.debugOverrideCachedGitPath(null));
    IOOverrides.global = RedirectConfigIO(temp)..checkRedirected();
    addTearDown(() => IOOverrides.global = null);

    await tester.runAsync(() async {
      await startGitDialog(tester,
          OdooWorkspaceDialog(projectName: 'demo', projectPath: project));
      await pumpUntil(
          tester, 'the error', () => find.byType(SnackBar).evaluate().isNotEmpty);
      expect(shows('repo10-branch'), isFalse);

      fill(temp, {'works': ''});
      final list = find.byType(ListView).last;
      final last = find.textContaining('repo49-branch');
      for (var i = 0; i < 40 && last.evaluate().isEmpty; i++) {
        // Back and forth, because only a move asks for the next batch.
        await tester.drag(list, Offset(0, i.isEven ? -4000 : 300));
        await tester.pump(const Duration(milliseconds: 50));
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      await tester.drag(list, const Offset(0, -4000));
      await pumpUntil(tester, 'the last repo', () => last.evaluate().isNotEmpty);
      await gitIdle(tester);
    });
    expect(tester.takeException(), isNull);
  });
}
