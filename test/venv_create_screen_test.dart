// Regression test cho bug D3/D11/D12, phần tạo venv trên màn hình: nút kẹt ở
// "Creating", mất lỗi ở stdout, đổi tab lúc đang tạo thì venv không được lưu.
//
// Python là script `sh` giả trong thư mục tạm, đưa vào qua
// `PythonCheckerService.candidates`.

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/l10n/app_localizations.dart';
import 'package:odoo_auto_config/screens/venv_screen.dart';
import 'package:odoo_auto_config/services/python_checker_service.dart';
import 'package:path/path.dart' as p;

import 'support/folders.dart';
import 'support/redirect_config_io.dart';
import 'support/widget_io.dart';

void main() {
  final l10n = lookupAppLocalizations(const Locale('en'));

  late String temp;
  late String project;
  late String venv;
  late ProviderContainer container;

  setUp(() async {
    final created = await Directory.systemTemp.createTemp('oac_venv_create_');
    addTearDown(() => created.delete(recursive: true));
    temp = await created.resolveSymbolicLinks();
    project = p.join(temp, 'project');
    venv = p.join(project, 'venv');
    fill(temp, {
      configFileName: jsonEncode({'registered_venvs': []}),
    });
    IOOverrides.global = RedirectConfigIO(temp)..checkRedirected();
    addTearDown(() => IOOverrides.global = null);
    container = ProviderContainer();
    addTearDown(container.dispose);
  });

  /// Python giả: qua được mọi bước dò; `-m venv` chạy [create].
  void fakePython(String create) {
    final path = writeScript(p.join(temp, 'fake', 'python3.12'), '''
case "\$*" in
  --version) echo Python 3.12.1 ;;
  "-m pip --version") echo pip 24.0 ;;
  "-c import venv") ;;
  *) $create ;;
esac''');
    final original = PythonCheckerService.candidates;
    addTearDown(() => PythonCheckerService.candidates = original);
    PythonCheckerService.candidates = () => [path];
  }

  const works = r'mkdir -p "$3/bin"; echo cfg > "$3/pyvenv.cfg"; '
      r'cp "$0" "$3/bin/python"';

  List<Object?> registered() => [
        for (final entry in (jsonDecode(snapshot(temp)[configFileName]!)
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

  final button = find.widgetWithText(FilledButton, l10n.createVenv);

  Future<void> create(WidgetTester tester,
      {String name = 'venv', String? target}) async {
    // Rộng: path tạm dài làm tràn dropdown chọn python với font của test.
    tester.view.physicalSize = const Size(3000, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await show(tester, const VenvScreen());
    await tester.tap(find.widgetWithText(Tab, l10n.createNew));
    await pumpUntil(tester, 'form tạo venv', () => button.evaluate().isNotEmpty);
    await tester.enterText(
        find.widgetWithText(TextField, l10n.targetDirectory), target ?? project);
    await tester.enterText(find.widgetWithText(TextField, l10n.venvName), name);
    await tester.pump();
    await tester.tap(button);
    await tester.pump();
  }

  Future<void> log(WidgetTester tester, String text) => pumpUntil(tester,
      'log "$text"', () => find.textContaining(text).evaluate().isNotEmpty);

  /// Nút bật lại, không có gì được lưu.
  Future<void> expectFailed(WidgetTester tester) async {
    await pumpUntil(tester, 'nút Create bật lại',
        () => button.evaluate().isNotEmpty);
    expect(tester.widget<FilledButton>(button).onPressed, isNotNull);
    expect(registered(), isEmpty);
    expect(find.textContaining('created successfully'), findsNothing);
  }

  // Regression test for A14: the spinner turned for ever.
  testWidgets('a search for Python that throws ends the spinner',
      (tester) async {
    final original = PythonCheckerService.candidates;
    addTearDown(() => PythonCheckerService.candidates = original);
    PythonCheckerService.candidates = () => throw StateError('no PATH');
    await tester.runAsync(() async {
      await show(tester, const VenvScreen());
      await tester.tap(find.widgetWithText(Tab, l10n.createNew));
      await pumpUntil(tester, 'the form', () => button.evaluate().isNotEmpty);
    });
    expect(tester.takeException(), isNull);
  });

  testWidgets('the screen closed during the search for Python throws nothing',
      (tester) async {
    final go = p.join(temp, 'go');
    fakePython(works);
    final python = PythonCheckerService.candidates().single;
    final slow = writeScript(p.join(temp, 'slow', 'python3.12'), '''
touch '$temp/asked'; i=0
while [ ! -e '$go' ] && [ \$i -lt 200 ]; do sleep 0.05; i=\$((i+1)); done
[ "\$*" != "-c import venv" ] || touch '$temp/ended'
exec '$python' "\$@"''');
    PythonCheckerService.candidates = () => [slow];
    await tester.runAsync(() async {
      await show(tester, const VenvScreen());
      await pumpUntil(tester, 'the search',
          () => snapshot(temp).containsKey('asked'));
      await show(tester, const Text('another tab'));
      fill(temp, {'go': ''});
      await pumpUntil(tester, 'its end',
          () => snapshot(temp).containsKey('ended'));
      await Future<void>.delayed(const Duration(milliseconds: 300));
      await tester.pump();
    });
    expect(tester.takeException(), isNull);
  });

  testWidgets('creates and registers a venv', (tester) async {
    fakePython(works);
    await tester.runAsync(() async {
      await create(tester);
      await log(tester, 'Venv registered successfully!');
    });
    expect(registered(), [venv]);
    expect(snapshot(venv), contains('bin/python'));
  });

  testWidgets('a name that is not a folder name is refused', (tester) async {
    fakePython(works);
    final before = fill(project, userFiles);
    await tester.runAsync(() async {
      await create(tester, name: ' ');
      await log(tester, '[ERROR] ${l10n.folderNameInvalid}');
      await expectFailed(tester);
    });
    expect(snapshot(project), before);
  });

  testWidgets('a folder in use is refused, unchanged', (tester) async {
    fakePython(works);
    final before = fill(venv, userFiles);
    await tester.runAsync(() async {
      await create(tester);
      await log(tester, l10n.folderTaken(venv));
      await expectFailed(tester);
    });
    expect(find.textContaining(l10n.folderTakenOtherName), findsOneWidget);
    expect(snapshot(venv), before);
  });

  testWidgets('a failed run shows both outputs', (tester) async {
    fakePython('echo apt install python3-venv; echo boom >&2; exit 1');
    await tester.runAsync(() async {
      await create(tester);
      await log(tester, 'boom');
      await expectFailed(tester);
    });
    expect(find.textContaining('apt install python3-venv'), findsOneWidget);
  });

  testWidgets('an exception is shown and does not lock the button',
      (tester) async {
    fakePython(works);
    fill(temp, {'file': 'x'});
    await tester.runAsync(() async {
      // Thư mục cha là một file: không tạo được.
      await create(tester, target: p.join(temp, 'file', 'x'));
      await log(tester, '[ERROR] ');
      await expectFailed(tester);
    });
  });

  testWidgets('a tab switch while the venv is created still registers it',
      (tester) async {
    final asked = p.join(temp, 'asked');
    final go = p.join(temp, 'go');
    fakePython("touch '$asked'; i=0; while [ ! -e '$go' ] && [ \$i -lt 200 ]; "
        'do sleep 0.05; i=\$((i+1)); done; $works');
    await tester.runAsync(() async {
      await create(tester);
      await pumpUntil(tester, 'python được gọi',
          () => snapshot(temp).containsKey('asked'));
      await show(tester, const Text('another tab'));
      fill(temp, {'go': ''});
      await pumpUntil(tester, 'venv được lưu', () => registered().isNotEmpty);
      await savesDone();
    });
    expect(registered(), [venv]);
    expect(tester.takeException(), isNull);
  });
}
