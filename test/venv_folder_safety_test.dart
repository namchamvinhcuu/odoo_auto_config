// Regression test cho bug D3/D11/D12: xóa venv xóa cả project có `pyvenv.cfg` ở gốc;
// tạo venv đè lên venv cũ; đổi tab lúc quét thì mất kết quả.
//
// File là thật, trong thư mục tạm; python là script `sh` giả. Phần tạo venv trên màn
// hình nằm trong `venv_create_screen_test.dart`.

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/l10n/app_localizations.dart';
import 'package:odoo_auto_config/models/venv_config.dart';
import 'package:odoo_auto_config/providers/venv_provider.dart';
import 'package:odoo_auto_config/screens/venv_screen.dart';
import 'package:odoo_auto_config/services/new_folder.dart';
import 'package:odoo_auto_config/services/python_checker_service.dart';
import 'package:odoo_auto_config/services/venv_service.dart';
import 'package:path/path.dart' as p;

import 'support/folders.dart';
import 'support/redirect_config_io.dart';
import 'support/widget_io.dart';

void main() {
  final service = VenvService();

  late String temp;
  late String venv;

  setUp(() async {
    final created = await Directory.systemTemp.createTemp('oac_venv_');
    addTearDown(() => created.delete(recursive: true));
    temp = await created.resolveSymbolicLinks();
    venv = p.join(temp, 'project', 'venv');
  });

  /// Venv như `python -m venv`, uv và pip để lại; `bin/python` là script [python].
  void writeVenv(String path, {String python = 'echo Python 3.12.1'}) {
    fill(path, {
      'pyvenv.cfg': 'version = 3.12.1\n',
      '.gitignore': '*\n',
      '.lock': '',
      'CACHEDIR.TAG': 'x',
      '.DS_Store': '\x00',
      'include/x.h': '',
      'share/man/x.1': '',
      'etc/jupyter/x.json': '{}',
      'lib/python3.12/site-packages/odoo.py': 'x',
    });
    Link(p.join(path, 'lib64')).createSync('lib');
    writeScript(p.join(path, 'bin', 'python'), python);
  }

  group('VenvService.createVenv', () {
    /// Lần chạy nào của python giả cũng để lại file này.
    late String ran;

    setUp(() => ran = p.join(temp, 'ran'));

    /// Python giả: tạo một phần của venv, rồi chạy [end].
    VenvConfig config({String name = 'venv', String end = 'exit 0'}) =>
        VenvConfig(
          pythonPath: writeScript(p.join(temp, 'python'), '''
touch '$ran'
mkdir -p "\$3/bin"
echo cfg > "\$3/pyvenv.cfg"
$end'''),
          targetDirectory: p.join(temp, 'project'),
          venvName: name,
        );

    for (final name in ['', '.', '..', 'a/b', r'a\b']) {
      test('refuses the name "$name" and changes nothing', () async {
        final wrong = config(name: name);
        fill(p.join(temp, 'project'), userFiles);
        final before = snapshot(temp);

        expect(NewFolder.isValidName(name), isFalse);
        await expectLater(service.createVenv(wrong), throwsArgumentError);

        expect(snapshot(temp), before);
      });
    }

    test('refuses a folder in use and keeps every byte of it', () async {
      final config_ = config();
      writeVenv(venv);
      final before = snapshot(temp);

      await expectLater(service.createVenv(config_),
          throwsA(isA<FolderTakenException>().having((e) => e.path, 'path', venv)));

      expect(snapshot(temp), before);
    });

    for (final exists in [false, true]) {
      test(
          'a failed run returns both outputs and leaves '
          '${exists ? 'the empty folder that was there' : 'no folder'}, '
          'and a retry works', () async {
        final broken = config(
            end: 'echo "apt install python3-venv"; echo "boom" >&2; exit 1');
        fill(p.join(temp, 'project'), userFiles);
        if (exists) Directory(venv).createSync();
        final before = snapshot(p.join(temp, 'project'));

        final result = await service.createVenv(broken);

        expect(File(ran).existsSync(), isTrue);
        expect((result.isSuccess, result.stdout, result.stderr),
            (false, 'apt install python3-venv', 'boom'));
        expect(snapshot(p.join(temp, 'project')), before);

        // Tên bắt đầu bằng dấu chấm cũng là một tên bình thường.
        for (final name in ['venv', '.venv']) {
          expect((await service.createVenv(config(name: name))).isSuccess, isTrue);
          expect(snapshot(p.join(temp, 'project', name)),
              containsPair('pyvenv.cfg', 'cfg\n'));
        }
      });
    }
  });

  group('VenvService.deleteVenv', () {
    test('deletes a venv, but not what its links point to', () async {
      writeVenv(venv);
      fill(p.join(temp, 'project'), userFiles);
      final python = p.join(temp, 'python3.12');
      final before = fill(python, {'python3': 'binary', 'lib/os.py': 'os'});
      Link(p.join(venv, 'bin', 'python3')).createSync(p.join(python, 'python3'));
      Link(p.join(venv, 'lib', 'python3.13t')).createSync(python);
      fill(venv, {
        'lib/pypy3.10/site-packages/x.py': 'x',
        'lib/.DS_Store': '\x00',
      });

      expect(await service.deleteVenv(venv), isNull);

      expect(Directory(venv).existsSync(), isFalse);
      expect(snapshot(p.join(temp, 'project')),
          containsPair('odoo.conf', userFiles['odoo.conf']));
      expect(snapshot(python), before);
    });

    // Tên có thể có trong venv nhưng ở đây là của người dùng.
    for (final (name, files) in [
      ('scripts', {'scripts/deploy.py': 'mine'}),
      ('lib/mine.py', {'lib/mine.py': 'mine'}),
      ('lib/python_tools', {'lib/python_tools/a.py': 'mine'}),
      ('lib64/mine.py', {'lib64/mine.py': 'mine'}),
    ]) {
      test('refuses a venv that also holds $name', () async {
        writeVenv(venv);
        if (name.startsWith('lib64')) Link(p.join(venv, 'lib64')).deleteSync();
        final before = fill(venv, files);

        expect(await service.deleteVenv(venv), [name]);

        expect(snapshot(venv), before);
      });
    }

    for (final end in ['', '/']) {
      test('deletes the link, not the venv, for a link given as "link$end"',
          () async {
        final real = p.join(temp, 'real');
        writeVenv(real);
        final before = snapshot(real);
        Link(p.join(temp, 'link')).createSync(real);

        expect(await service.deleteVenv('${p.join(temp, 'link')}$end'), isNull);

        expect(snapshot(temp).keys, isNot(contains('link')));
        expect(snapshot(real), before);
      });
    }

    test('has nothing to do when the folder is gone', () async {
      expect(await service.deleteVenv(venv), isNull);
    });
  });

  group('VenvScreen', () {
    final l10n = lookupAppLocalizations(const Locale('en'));

    late File config;
    late ProviderContainer container;

    setUp(() {
      config = File(p.join(temp, configFileName));
      IOOverrides.global = RedirectConfigIO(temp)..checkRedirected();
      addTearDown(() => IOOverrides.global = null);
      container = ProviderContainer();
      addTearDown(container.dispose);
      // Màn hình dò python ngay khi mở: không cho nó chạy bản thật nào.
      final original = PythonCheckerService.candidates;
      addTearDown(() => PythonCheckerService.candidates = original);
      PythonCheckerService.candidates = () => const [];
    });

    void register(List<String> paths) => fill(temp, {
          configFileName: jsonEncode({
            'registered_venvs': [
              for (final path in paths) {'path': path, 'label': 'mine'},
            ],
          }),
        });

    List<Object?> registered() => [
          for (final entry in (jsonDecode(config.readAsStringSync())
              as Map)['registered_venvs'] as List)
            (entry as Map)['path'],
        ];

    Future<void> show(WidgetTester tester, Widget body) =>
        tester.pumpWidget(UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('en'),
            home: Scaffold(body: body),
          ),
        ));

    /// Mở màn hình với danh sách venv đã đọc xong.
    Future<void> open(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await container.read(venvProvider.future);
      await show(tester, const VenvScreen());
    }

    Future<void> tap(WidgetTester tester, Finder finder) async {
      await tester.tap(finder);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
    }

    Future<void> text(WidgetTester tester, String text) => pumpUntil(tester,
        '"$text"', () => find.textContaining(text).evaluate().isNotEmpty);

    /// Xóa venv duy nhất trong danh sách, kèm file.
    Future<void> deleteWithFiles(WidgetTester tester) async {
      await open(tester);
      await tap(tester, find.byIcon(Icons.delete));
      await tap(tester, find.byType(Checkbox));
      await tap(tester, find.widgetWithText(FilledButton, l10n.delete));
    }

    final sources = {
      for (final name in ['a', 'b', 'c', 'd', 'e', 'f']) '$name.py': name,
    };
    for (final (name, files, message) in <(
      String,
      Map<String, String>,
      String Function(String)
    )>[
      (
        'a project with a venv in its root',
        {'pyvenv.cfg': 'version = 3.12\n', 'lib/x.py': 'x', ...userFiles},
        (path) => l10n.venvNotDeleted(
            path, '.git, addons, ignore_repos.txt, lib/x.py, odoo.conf'),
      ),
      (
        'a venv with more than five other files',
        {'pyvenv.cfg': 'version = 3.12\n', ...sources},
        (path) => l10n.venvNotDeleted(path, 'a.py, b.py, c.py, d.py, e.py, …'),
      ),
      (
        'a folder without pyvenv.cfg',
        {'bin/x': 'x', 'lib/x.py': 'x'},
        l10n.venvNotDeletedNoVenv,
      ),
    ]) {
      testWidgets('refuses to delete $name, which stays listed',
          (tester) async {
        final before = fill(venv, files);
        register([venv]);
        await tester.runAsync(() async {
          await deleteWithFiles(tester);
          await text(tester, message(venv));
          await savesDone();
        });

        expect(snapshot(venv), before);
        expect(registered(), [venv]);
        expect(find.text('mine'), findsOneWidget);
      });
    }

    testWidgets('a venv that cannot be deleted stays listed', (tester) async {
      writeVenv(venv);
      lockFolder(p.join(venv, 'bin'));
      register([venv]);
      await tester.runAsync(() async {
        await deleteWithFiles(tester);
        await text(tester, l10n.failedToDelete(''));
        await savesDone();
      });

      expect(snapshot(venv), contains('bin/python'));
      expect(registered(), [venv]);
    });

    testWidgets('deletes a venv and its entry', (tester) async {
      writeVenv(venv);
      register([venv]);
      await tester.runAsync(() async {
        await deleteWithFiles(tester);
        await text(tester, l10n.noRegisteredVenvs);
      });

      expect(Directory(venv).existsSync(), isFalse);
      expect(registered(), isEmpty);
    });

    /// Quét [dir] ở tab Scan.
    Future<void> scan(WidgetTester tester, String dir) async {
      await open(tester);
      await tap(tester, find.widgetWithText(Tab, l10n.scan));
      await tester.enterText(
          find.widgetWithText(TextField, l10n.scanDirectory), dir);
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, l10n.scan));
      await tester.pump();
    }

    testWidgets('a tab switch during a scan still registers what it finds',
        (tester) async {
      final asked = p.join(temp, 'asked');
      final go = p.join(temp, 'go');
      // Dừng việc quét cho tới khi có file `go`, tối đa khoảng 10 giây.
      writeVenv(venv, python: '''
touch '$asked'
i=0
while [ ! -e '$go' ] && [ \$i -lt 200 ]; do sleep 0.05; i=\$((i+1)); done
echo Python 3.12.1''');
      register([]);
      await tester.runAsync(() async {
        await scan(tester, p.join(temp, 'project'));
        await pumpUntil(tester, 'việc quét gặp venv',
            () => snapshot(temp).containsKey('asked'));
        await show(tester, const Text('another tab'));
        expect(registered(), isEmpty);

        fill(temp, {'go': ''});
        await pumpUntil(tester, 'venv được lưu', () => registered().isNotEmpty);
        await savesDone();
      });

      expect(registered(), [venv]);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a failed scan says so and can be started again',
        (tester) async {
      register([]);
      await tester.runAsync(() async {
        // Ngoài thư mục tạm: `RedirectConfigIO` ném lỗi.
        await scan(tester, '/outside');
        await text(tester, l10n.venvScanFailed(''));
      });

      expect(find.text(l10n.scanning), findsNothing);
      expect(
          tester
              .widget<FilledButton>(find.widgetWithText(FilledButton, l10n.scan))
              .onPressed,
          isNotNull);
    });
  });
}
