// Regression test for D4: "Uninstall" of one Python removed another one, on Linux the
// one that the desktop needs.

@TestOn('!windows')
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/models/python_info.dart';
import 'package:odoo_auto_config/providers/settings_provider.dart';
import 'package:odoo_auto_config/screens/settings/python_tab.dart';
import 'package:odoo_auto_config/services/python_install_service.dart';
import 'package:path/path.dart' as p;

import 'support/folders.dart';
import 'support/git_dialogs.dart';

class _Settings extends SettingsNotifier {
  _Settings(this.python);

  final PythonInfo python;

  @override
  SettingsState build() => SettingsState(pythonResults: [python]);
}

void main() {
  // The commands of macOS and Windows are other ones.
  if (Platform.isLinux) {
    test('no Python can be uninstalled', () async {
      for (final path in [
        '/usr/bin/python3.12',
        '/home/linuxbrew/.linuxbrew/Cellar/python@3.12/3.12.1/bin/python3.12',
      ]) {
        expect(PythonInstallService.canUninstall(path, '3.12'), isFalse);
      }
      expect(PythonInstallService.uninstallCommand('3.12'), isNull);
    });

    testWidgets('the Python tab has no button for it', (tester) async {
      bigScreen(tester);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          settingsProvider.overrideWith(() => _Settings(const PythonInfo(
                executablePath: '/usr/bin/python3.12',
                version: '3.12.1',
                hasPip: true,
                pipVersion: '24.0',
                hasVenv: true,
              ))),
        ],
        child: gitApp(const PythonTab()),
      ));
      await tester.pump();

      expect(find.text('/usr/bin/python3.12'), findsOneWidget);
      expect(find.byIcon(Icons.delete_outline), findsNothing);
    });
  }

  // `winget uninstall Python.Python.3.11` removes that of python.org, whichever row
  // of the list the user is on.
  group('isFromPythonOrg', () {
    for (final path in [
      r'C:\Users\me\AppData\Local\Programs\Python\Python311\python.exe',
      r'C:\Program Files\Python311\python.exe',
      r'C:\Program Files (x86)\Python311-32\python.exe',
      r'C:\Program Files (Arm)\Python311-arm64\python.exe',
      r'C:\Users\me\AppData\Local\Programs\Python\Python311-arm64\python.exe',
      r'c:\program files\PYTHON311\Python.EXE',
    ]) {
      test('is true for $path', () {
        expect(PythonInstallService.isFromPythonOrg(path, '3.11'), isTrue);
        for (final other in ['3.1', '3.12', '3.10']) {
          expect(PythonInstallService.isFromPythonOrg(path, other), isFalse,
              reason: other);
        }
      });
    }

    for (final (path, version) in [
      (r'C:\Users\me\miniconda3\python.exe', '3.11'),
      (r'C:\Users\me\miniconda3\envs\Python311\python.exe', '3.11'),
      (r'C:\Users\me\scoop\apps\python\current\python.exe', '3.11'),
      (r'C:\Users\me\.pyenv\pyenv-win\versions\3.11.4\python.exe', '3.11'),
      (r'C:\Users\me\AppData\Local\Microsoft\WindowsApps\python.exe', '3.11'),
      (r'C:\Users\me\AppData\Local\Python\pythoncore-3.14-64\python.exe', '3.14'),
      // Of Visual Studio.
      (
        r'C:\Program Files (x86)\Microsoft Visual Studio\Shared\Python39_64\python.exe',
        '3.9'
      ),
      (r'C:\Python311\python.exe', '3.11'),
      (r'C:\Program Files\Python312\python.exe', '3.11'),
      (r'C:\Program Files\Python313\python.exe', '3.1'),
      (r'C:\Program Files\Python311\python.exe', ''),
      (r'C:\Program Files\Python311\venv\Scripts\python.exe', '3.11'),
      (r'C:\Program Files\Python311-mine\python.exe', '3.11'),
      (r'C:\Windows\py.exe', '3.11'),
      ('py -3.11', '3.11'),
    ]) {
      test('is false for $path and "$version"', () {
        expect(PythonInstallService.isFromPythonOrg(path, version), isFalse);
      });
    }
  });

  group('isFromHomebrew', () {
    late String prefix;

    setUp(() {
      final created = Directory.systemTemp.createTempSync('homebrew_');
      addTearDown(() => created.deleteSync(recursive: true));
      prefix = created.resolveSymbolicLinksSync();
      fill(prefix, {
        'Cellar/python@3.12/3.12.1/bin/python3.12': '',
        'Cellar/python@3.13/3.13.0/bin/python3.13': '',
        'Frameworks/Python.framework/Versions/3.12/bin/python3.12': '',
        'bin/.keep': '',
        'opt/.keep': '',
      });
    });

    /// Links `bin/[name]` to [target], as Homebrew does. Returns its path.
    String link(String name, String target) {
      final path = p.join(prefix, 'bin', name);
      Link(path).createSync(target);
      return path;
    }

    test('is true for a link into the Cellar, also through other links', () {
      Link(p.join(prefix, 'opt', 'python@3.12'))
          .createSync('../Cellar/python@3.12/3.12.1');
      final versioned = link('python3.12', '../opt/python@3.12/bin/python3.12');
      final plain = link('python3', 'python3.12');

      expect(PythonInstallService.isFromHomebrew(versioned, '3.12'), isTrue);
      expect(PythonInstallService.isFromHomebrew(plain, '3.12'), isTrue);
    });

    test('is false for another version of Homebrew', () {
      final path = link('python3', '../Cellar/python@3.13/3.13.0/bin/python3.13');
      expect(PythonInstallService.isFromHomebrew(path, '3.12'), isFalse);
      expect(PythonInstallService.isFromHomebrew(path, '3.1'), isFalse);
      expect(PythonInstallService.isFromHomebrew(path, '3.13'), isTrue);
    });

    // The installer of python.org also links into /usr/local/bin.
    test('is false for a Python from elsewhere in the same folder', () {
      final path = link('python3.12',
          '../Frameworks/Python.framework/Versions/3.12/bin/python3.12');
      expect(PythonInstallService.isFromHomebrew(path, '3.12'), isFalse);
    });

    test('is false for a file that is gone', () {
      final broken = link('python3.12', '../Cellar/python@3.12/none/python3.12');
      expect(PythonInstallService.isFromHomebrew(broken, '3.12'), isFalse);
      expect(PythonInstallService.isFromHomebrew('/none/python3', '3.12'), isFalse);
    });
  });
}
