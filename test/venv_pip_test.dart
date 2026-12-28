// Pip in a venv. The Python of the venv is a `sh` script that records how it is
// called; `bin/pip` starts the Python of the project the venv was made in, as the
// first line of a real one does.
//
// Regression test for D10 (a copied project installed into the original), D19 (the pip
// dialog stayed locked) and D20 (`-e ./lib` in requirements.txt).

@TestOn('!windows')
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/screens/venv/install_requirements_dialog.dart';
import 'package:odoo_auto_config/screens/venv/package_list_dialog.dart';
import 'package:odoo_auto_config/screens/venv/pip_install_dialog.dart';
import 'package:odoo_auto_config/services/venv_service.dart';
import 'package:path/path.dart' as p;

import 'support/folders.dart';
import 'support/git_dialogs.dart';
import 'support/widget_io.dart';

void main() {
  late String temp;
  late String venv;

  /// `<venv>|<working directory>|<arguments>` of every start of a Python.
  List<String> starts() {
    final log = File(p.join(temp, 'starts'));
    return log.existsSync() ? log.readAsLinesSync() : [];
  }

  /// A venv in [project] whose pip does [pip].
  String makeVenv(String project, {String pip = 'echo ok'}) {
    final path = p.join(temp, project, 'venv');
    writeScript(p.join(path, 'bin', 'python'), '''
echo "\$(dirname "\$(dirname "\$0")")|\$(pwd)|\$*" >> '$temp/starts'
[ "\$1" != --version ] || { echo Python 3.12.1; exit; }
$pip''');
    writeScript(p.join(path, 'bin', 'pip'), 'exec $path/bin/python -m pip "\$@"');
    fill(path, {'pyvenv.cfg': ''});
    return path;
  }

  setUp(() {
    final created = Directory.systemTemp.createTempSync('venv_pip_');
    addTearDown(() => created.deleteSync(recursive: true));
    temp = created.resolveSymbolicLinksSync();
    venv = makeVenv('project');
  });

  group('VenvService', () {
    test('a copied venv installs into the copy', () async {
      final copy = p.join(temp, 'copy');
      expect(
          Process.runSync('cp', ['-R', p.join(temp, 'project'), copy]).exitCode,
          0);

      final result =
          await VenvService().installPackage(p.join(copy, 'venv'), 'requests');

      expect(result.exitCode, 0);
      expect(starts(), hasLength(1));
      expect(starts().single, startsWith('${p.join(copy, 'venv')}|'));
    });

    // `-I`: a json.py in the working directory would be used by pip.
    test('modules of the working directory cannot replace those of pip',
        () async {
      await VenvService.pip(venv, ['list', '--format=json'],
          workingDirectory: temp);
      expect(starts(), ['$venv|$temp|-I -m pip list --format=json']);
    });

    test('paths in requirements.txt are relative to its folder', () async {
      makeVenv('project', pip: r'''
file=$6
while read -r option path; do
  [ -d "$path" ] || { echo "$path is not a valid editable requirement" >&2; exit 1; }
done < "$file"
echo installed''');
      fill(temp, {
        'code/requirements.txt': '-e ./lib\n',
        'code/lib/setup.py': '',
      });
      final file = p.join(temp, 'code', 'requirements.txt');

      final result = await VenvService().installRequirements(venv, file);

      expect(starts(),
          ['$venv|${p.join(temp, 'code')}|-I -m pip install -r $file']);
      expect((result.exitCode, result.stdout, result.stderr),
          (0, 'installed', ''));
    });

    test('inspectVenv reads the versions of Python and pip', () async {
      makeVenv('project', pip: 'echo "pip 24.3.1 from /x (python 3.12)"');
      final info = (await VenvService().inspectVenv(venv))!;
      expect((info.isValid, info.pythonVersion, info.pipVersion),
          (true, '3.12.1', '24.3.1'));
    });

    test('inspectVenv of a venv without pip', () async {
      makeVenv('project', pip: 'echo "No module named pip" >&2; exit 1');
      final info = (await VenvService().inspectVenv(venv))!;
      expect((info.isValid, info.pythonVersion, info.pipVersion),
          (true, '3.12.1', ''));
    });
  });

  /// The texts on the screen that contain [text].
  bool shows(String text) => find.textContaining(text).evaluate().isNotEmpty;

  /// A script that says it runs, and goes on after [go].
  String held(String then) => ': > $temp/reached; n=0\n'
      'while [ ! -e $temp/go ] && [ \$n -lt 400 ]; do sleep 0.05; n=\$((n+1)); done\n'
      '$then';
  bool reached() => File(p.join(temp, 'reached')).existsSync();
  void go() => fill(temp, {'go': ''});

  Future<void> escape(WidgetTester tester) async {
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  group('PipInstallDialog', () {
    Future<void> install(WidgetTester tester) async {
      await startGitDialog(
          tester, PipInstallDialog(venvPath: venv, venvName: 'venv'));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.enterText(find.byType(TextField), 'pip install one two');
      await tester.tap(find.widgetWithText(FilledButton, 'Install'));
    }

    for (final (what, pip, line) in [
      ('a failure', 'echo "ERROR: no match" >&2; exit 1', 'ERROR: no match'),
      (
        'a failure that is not UTF-8',
        r"printf 'caf\351 bad\n' >&2; exit 1",
        'caf\uFFFD bad',
      ),
    ]) {
      testWidgets('is locked while pip runs, and not after $what',
          (tester) async {
        await tester.runAsync(() async {
          makeVenv('project', pip: held(pip));
          await install(tester);
          await pumpUntil(tester, 'pip', reached);
          await escape(tester);
          expect(find.byType(PipInstallDialog), findsOneWidget);

          go();
          await pumpUntil(
              tester, 'result', () => shows('[ERROR] Installation failed'));
          expect(shows(line), isTrue);
          expect(starts().single, endsWith('|-I -m pip install one two'));
          // Ready for another try.
          await tester.enterText(find.byType(TextField), 'three');
          await tester.tap(find.widgetWithText(FilledButton, 'Install'));
          await pumpUntil(tester, 'second run', () => starts().length == 2);
          expect(starts().last, endsWith('|-I -m pip install three'));
          await pumpUntil(
              tester,
              'second result',
              () => find.widgetWithText(FilledButton, 'Install').evaluate().isNotEmpty);
          await closeGitDialog(tester);
        });
      });
    }

    // Regression test: the bytes of the second one made it "Installation failed".
    for (final (what, pip, line) in [
      ('a success', 'echo ok', 'ok'),
      ('a success that is not UTF-8', r"printf 'caf\351 ok\n'", 'caf\uFFFD ok'),
    ]) {
      testWidgets('$what is reported', (tester) async {
        await tester.runAsync(() async {
          makeVenv('project', pip: pip);
          await install(tester);
          await pumpUntil(tester, 'result',
              () => shows('[+] Packages') || shows('[ERROR]'));
          expect(shows('[+] Packages installed successfully!'), isTrue);
          expect(shows('[ERROR]'), isFalse);
          expect(shows(line), isTrue);
          await escape(tester);
          expect(find.byType(PipInstallDialog), findsNothing);
        });
      });
    }
  });

  group('PackageListDialog', () {
    testWidgets('lists the packages of the venv', (tester) async {
      await tester.runAsync(() async {
        makeVenv('project',
            pip: '''echo '[{"name":"zope","version":"5.0"},'''
                '''{"name":"Babel","version":"2.1"}]' ''');
        await openGitDialog(tester, PackageListDialog(venvPath: venv));
        expect(tester.getTopLeft(find.text('Babel')).dy,
            lessThan(tester.getTopLeft(find.text('zope')).dy));
        expect(find.text('5.0'), findsOneWidget);
        expect(starts().single, endsWith('|-I -m pip list --format=json'));
      });
    });

    testWidgets('shows why pip failed', (tester) async {
      await tester.runAsync(() async {
        makeVenv('project', pip: 'echo "No module named pip" >&2; exit 1');
        await openGitDialog(tester, PackageListDialog(venvPath: venv));
        expect(shows('No module named pip'), isTrue);
      });
    });

    for (final (what, output, code) in [
      ('a list', '[]', 0),
      ('an error', '', 1),
      ('no JSON', 'oops', 0),
    ]) {
      testWidgets('can be closed while it loads: $what', (tester) async {
        await tester.runAsync(() async {
          makeVenv('project',
              pip: held("echo '$output'; : > $temp/ended; exit $code"));
          await startGitDialog(tester, PackageListDialog(venvPath: venv));
          await pumpUntil(tester, 'pip', reached);
          await escape(tester);
          expect(find.byType(PackageListDialog), findsNothing);

          go();
          await pumpUntil(tester, 'end of pip',
              () => File(p.join(temp, 'ended')).existsSync());
          // Enough for the dialog to go on, and for its error to reach the test.
          await Future<void>.delayed(const Duration(milliseconds: 500));
          await tester.pump();
          expect(tester.takeException(), isNull);
        });
      });
    }
  });

  testWidgets('InstallRequirementsDialog names the Python it uses and unlocks',
      (tester) async {
    await tester.runAsync(() async {
      makeVenv('project', pip: 'echo "bad line" >&2; exit 1');
      fill(temp, {'code/requirements.txt': ''});
      await openGitDialog(
          tester,
          InstallRequirementsDialog(
            venvPath: venv,
            requirementsFile: p.join(temp, 'code', 'requirements.txt'),
            venvService: VenvService(),
          ));
      expect(
          gitLog(tester),
          containsAllInOrder([
            '    pip: $venv/bin/python -m pip',
            '[ERROR] Installation failed',
            'bad line',
          ]));
      await closeGitDialog(tester);
    });
  });
}
