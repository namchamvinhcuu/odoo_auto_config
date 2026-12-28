// The part of `installers_test.dart` that runs in a process of its own, with fakes of
// pkexec, systemctl, docker and so on first in the PATH, and a temporary HOME.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/providers/environment_provider.dart';
import 'package:odoo_auto_config/screens/environment_screen.dart';
import 'package:odoo_auto_config/screens/settings/docker_install_dialog.dart';
import 'package:odoo_auto_config/screens/settings/nginx_init_dialog.dart';
import 'package:odoo_auto_config/services/docker_install_service.dart';
import 'package:odoo_auto_config/services/git_service.dart';
import 'package:odoo_auto_config/services/nginx_service.dart';
import 'package:odoo_auto_config/services/platform_service.dart';
import 'package:odoo_auto_config/services/postgres_service.dart';
import 'package:odoo_auto_config/services/python_checker_service.dart';
import 'package:odoo_auto_config/services/python_install_service.dart';
import 'package:odoo_auto_config/widgets/log_output.dart';
import 'package:odoo_auto_config/widgets/vscode_install_dialog.dart';

import 'fake_tools.dart';
import 'git_dialogs.dart';
import 'widget_io.dart';

typedef _Install = Future<int> Function(void Function(String line) log);

void main() {
  requireFakeTools();

  group('install', () {
    final installers = <String, _Install>{
      'Git': GitService.install,
      'GitHub CLI': PlatformService.installGh,
      'VSCode': PlatformService.installVscode,
      'Python': (log) => PythonInstallService.install('3.12', log),
      'Docker': DockerInstallService.install,
      'PostgreSQL': PostgresService.install,
      'mkcert': NginxService.installMkcert,
    };

    installers.forEach((name, install) {
      test('$name goes on after output that is not UTF-8', () async {
        answer('pkexec', '$latin1Line; sleep 0.2; echo end; : > "\$root/done"');
        answer('mkcert', ':');
        final lines = <String>[];

        expect(await install(lines.add), 0);

        expect(stateHas('done'), isTrue);
        expect(calls('pkexec'), hasLength(1));
        expect(lines, containsAllInOrder([latin1Shown, 'end']));
        expect(lines.where((line) => line.startsWith('[ERROR]')), isEmpty);
        expect(lines.join('\n'), contains('successfully!'));
      });

      test('$name reports a failure', () async {
        answer('pkexec', 'echo "E: locked" >&2; exit 100');
        final lines = <String>[];

        expect(await install(lines.add), 100);

        expect(lines, contains('[WARN] E: locked'));
        expect(lines.last, '[ERROR] Installation failed with exit code 100');
        expect(lines.join('\n'), isNot(contains('successfully!')));
      });
    });

    // Regression test: "Done!" was shown, and the browser did not trust any page.
    test('a failed `mkcert -install` is a failure', () async {
      answer('pkexec', 'echo installed');
      answer('mkcert', 'echo "ERROR: no certutil" >&2; exit 4');
      final lines = <String>[];

      expect(await NginxService.installMkcert(lines.add), 4);

      expect(calls('mkcert'), ['mkcert -install']);
      expect(lines, contains('ERROR: no certutil'));
      expect(lines.last, startsWith('[ERROR] The local CA is not installed'));
      expect(lines, isNot(contains('[+] Done!')));
    });

    test('a `mkcert -install` that works may print anything', () async {
      answer('pkexec', 'echo installed');
      answer('mkcert', '$latin1Line; $latin1Line >&2');
      final lines = <String>[];

      expect(await NginxService.installMkcert(lines.add), 0);
      expect(lines.last, '[+] Done!');
    });

    test('Python is not uninstalled on Linux', () async {
      final lines = <String>[];
      expect(await PythonInstallService.uninstall('3.12', lines.add), -1);
      expect(calls(), isEmpty);
      expect(lines.single, startsWith('[ERROR]'));
    });
  });

  group('docker', () {
    setUp(() {
      final interval = DockerInstallService.pollInterval;
      addTearDown(() => DockerInstallService.pollInterval = interval);
      DockerInstallService.pollInterval = const Duration(milliseconds: 20);
      answer('docker', r'''
[ ! -e "$root/daemon" ] || exit 0
[ ! -e "$root/denied" ] || {
  echo "permission denied while trying to connect to the Docker daemon socket" >&2; exit 1; }
echo "Cannot connect to the Docker daemon" >&2; exit 1''');
      answer('systemctl', 'echo "Unit docker-desktop.service not found." >&2; exit 5');
      answer('pkexec', r': > "$root/daemon"');
    });

    /// Docker answers the third `docker info`, and [error] before that.
    void runsFromThirdInfo(String error) => answer('docker', '''
echo >> "\$root/infos"
[ "\$(wc -l < "\$root/infos")" -lt 3 ] || exit 0
echo "$error" >&2; exit 1''');

    List<String> startCalls() => [...calls('systemctl'), ...calls('pkexec')];

    const user = 'systemctl --user start docker-desktop';
    const system = 'pkexec systemctl start docker';

    test('that already runs is not started', () async {
      setState('daemon');
      expect(await DockerInstallService.start(),
          (result: DockerStartResult.running, detail: ''));
      expect(startCalls(), isEmpty);
    });

    test('that denies this user is not started again as a service', () async {
      setState('denied');
      expect(await DockerInstallService.start(),
          (result: DockerStartResult.denied, detail: ''));
      expect(startCalls(), [user]);
      expect(calls('docker'), hasLength(1));
    });

    // The system service denies this user until Docker Desktop answers.
    test('from Docker Desktop is waited for while the service denies', () async {
      runsFromThirdInfo('permission denied');
      answer('systemctl', ':');
      expect(await DockerInstallService.start(),
          (result: DockerStartResult.running, detail: ''));
      expect(startCalls(), [user]);
      expect(calls('docker'), hasLength(3));
    });

    test('from Docker Desktop that never answers leaves the denial', () async {
      setState('denied');
      answer('systemctl', ':');
      expect(await DockerInstallService.start(),
          (result: DockerStartResult.denied, detail: ''));
      expect(startCalls(), [user]);
      expect(calls('docker'), hasLength(16));
    });

    group('output that is not UTF-8', () {
      test('does not hide that it runs', () async {
        answer('docker', latin1Line);
        expect(await DockerInstallService.isRunning(), isTrue);
        expect(await DockerInstallService.start(),
            (result: DockerStartResult.running, detail: ''));
        expect(startCalls(), isEmpty);
      });

      test('does not hide that Docker Desktop was started', () async {
        answer('systemctl', '$latin1Line; : > "\$root/daemon"');
        expect((await DockerInstallService.start()).result,
            DockerStartResult.running);
        expect(startCalls(), [user]);
      });

      test('does not hide that the service was started', () async {
        answer('pkexec', '$latin1Line; : > "\$root/daemon"');
        expect((await DockerInstallService.start()).result,
            DockerStartResult.running);
      });

      test('does not hide why the start failed', () async {
        answer('pkexec', '$latin1Line >&2; exit 1');
        expect(await DockerInstallService.start(),
            (result: DockerStartResult.failed, detail: latin1Shown));
      });
    });

    // Regression test for D9: only the unit of Docker Desktop was started.
    test('without Docker Desktop is started as a system service', () async {
      expect(await DockerInstallService.start(),
          (result: DockerStartResult.running, detail: ''));
      expect(startCalls(), [user, system]);
    });

    test('from Docker Desktop needs no password', () async {
      answer('systemctl', r': > "$root/daemon"');
      expect(await DockerInstallService.start(),
          (result: DockerStartResult.running, detail: ''));
      expect(startCalls(), [user]);
    });

    test('that denies this user after the start says so', () async {
      answer('pkexec', r': > "$root/denied"');
      expect((await DockerInstallService.start()).result,
          DockerStartResult.denied);
      expect(startCalls(), [user, system]);
      // At the first answer, not after 15 of them.
      expect(calls('docker'), hasLength(2));
    });

    test('that cannot be started gives the reason of the system', () async {
      answer('pkexec', 'echo "Unit docker.service not found." >&2; exit 5');
      expect(await DockerInstallService.start(), (
        result: DockerStartResult.failed,
        detail: 'Unit docker.service not found.'
      ));
      expect(calls('docker'), hasLength(1));
    });

    test('that fails without a word gives the exit code', () async {
      answer('pkexec', 'exit 126');
      expect(await DockerInstallService.start(),
          (result: DockerStartResult.failed, detail: 'exit code 126'));
    });

    test('that needs a while is waited for', () async {
      runsFromThirdInfo('Cannot connect to the Docker daemon');
      answer('pkexec', ':');
      expect((await DockerInstallService.start()).result,
          DockerStartResult.running);
      expect(calls('docker'), hasLength(3));
    });

    test('that stays silent is not called running', () async {
      answer('pkexec', ':');
      expect(await DockerInstallService.start(),
          (result: DockerStartResult.noAnswer, detail: ''));
      // Once before the start, then 15 times.
      expect(calls('docker'), hasLength(16));
    });

    testWidgets('install dialog shows why the start failed', (tester) async {
      await tester.runAsync(() async {
        var installed = 0;
        answer('which', r'command -v "$1"');
        answer('pkexec', r'''
[ "$1" != systemctl ] || { echo "Unit docker is masked." >&2; exit 1; }
echo installed''');
        await openGitDialog(
            tester, DockerInstallDialog(onInstalled: () => installed++));
        await tester.tap(find.text('Install Docker').last);
        await pumpUntil(tester, 'installed',
            () => find.text('Start Docker').evaluate().isNotEmpty);
        expect(installed, 1);

        await tester.tap(find.text('Start Docker'));
        await pumpUntil(tester, 'result',
            () => gitLog(tester).any((line) => line.startsWith('[ERROR]')));
        expect(gitLog(tester).last, contains('Unit docker is masked.'));
        await closeGitDialog(tester);
      });
    });
  });

  group('environment', () {
    late ProviderContainer container;

    EnvironmentState env() => container.read(environmentProvider);
    EnvironmentNotifier notifier() =>
        container.read(environmentProvider.notifier);

    setUp(() {
      container = ProviderContainer();
      addTearDown(container.dispose);
    });

    /// The first check, which the provider starts by itself, is over.
    Future<void> ready() async {
      final done = Completer<void>();
      final sub = container.listen(environmentProvider, (_, next) {
        if (!next.loading && !done.isCompleted) done.complete();
      });
      addTearDown(sub.close);
      await done.future.timeout(const Duration(seconds: 20));
    }

    void breakCheck() {
      PythonCheckerService.candidates = () => throw StateError('no list');
    }

    const everything = ['git', 'python', 'code', 'gh', 'docker'];

    // Regression test for D13.
    test('a check installs nothing', () async {
      fakeMachine(installed: ['git', 'python', 'code', 'docker']);
      await ready();

      expect(env().ghInstalled, isFalse);
      expect(env().gitInstalled, isTrue);
      expect(env().gitVersion, '2.43.0');
      expect(env().pythonResults, hasLength(1));
      expect(env().vscodeInstalled, isTrue);
      expect((env().dockerInstalled, env().dockerRunning), (true, false));
      expect(env().checkError, isEmpty);
      expect(calls('pkexec'), isEmpty);
    });

    // Regression test for D22.
    test('a failed first check does not say what is installed', () async {
      fakeMachine(installed: everything);
      breakCheck();
      await ready();

      expect(env().checkError, contains('no list'));
      expect([
        env().gitInstalled,
        env().dockerInstalled,
        env().vscodeInstalled,
        env().ghInstalled,
        env().pythonResults,
      ], everyElement(isNull));
    });

    test('a failed check is cleared by the next good one', () async {
      fakeMachine(installed: everything);
      await ready();
      final works = PythonCheckerService.candidates;
      breakCheck();
      await notifier().checkAll();
      expect(env().checkError, contains('no list'));
      expect((env().loading, env().gitInstalled), (false, true));

      PythonCheckerService.candidates = works;
      clearState('git');
      await notifier().checkAll();
      expect(env().checkError, isEmpty);
      expect(env().gitInstalled, isFalse);
    });

    test('Start Docker returns the result and checks again', () async {
      final interval = DockerInstallService.pollInterval;
      addTearDown(() => DockerInstallService.pollInterval = interval);
      DockerInstallService.pollInterval = const Duration(milliseconds: 20);
      fakeMachine(installed: everything);
      answer('systemctl', 'exit 5');
      answer('pkexec', r': > "$root/daemon"');
      await ready();
      expect(env().dockerRunning, isFalse);

      final start = notifier().startDocker();
      expect(env().startingDocker, isTrue);
      expect((await start).result, DockerStartResult.running);
      expect((env().dockerRunning, env().startingDocker), (true, false));
    });

    test('Auto setup installs only what is missing', () async {
      fakeMachine(installed: ['git', 'python']);
      fakeInstaller();
      await ready();

      final setup = notifier().autoSetup();
      expect(env().autoInstalling, isTrue);
      expect(await setup, AutoSetupResult.done);

      expect(installs(), ['code', 'gh', 'docker']);
      expect(env().autoLog.last, '[+] Auto setup complete!');
      expect(env().autoLog, isNot(contains('━━━ Git ━━━')));
      expect(env().autoInstalling, isFalse);
      expect((env().vscodeInstalled, env().ghInstalled, env().dockerInstalled),
          (true, true, true));
    });

    // Regression test for D14.
    test('Auto setup goes on after a failure and names it at the end', () async {
      fakeMachine();
      fakeInstaller(fails: ['git', 'gh']);
      await ready();

      await notifier().autoSetup();

      expect(installs(), ['git', 'python', 'code', 'gh', 'docker']);
      expect(env().autoLog.last,
          '[ERROR] Not finished: Git, GitHub CLI. See the messages above.');
      expect(env().autoLog.join('\n'), isNot(contains('complete!')));
      expect(env().autoLog, contains('[WARN] E: broken git'));
      expect(env().autoInstalling, isFalse);
    });

    test('Auto setup says which installed programs it does not find', () async {
      fakeMachine(installed: ['git', 'python', 'docker']);
      fakeInstaller(unseen: ['code', 'gh']);
      await ready();

      await notifier().autoSetup();

      expect(env().autoLog.last,
          startsWith('[WARN] Installed, but not found yet: VSCode, GitHub CLI. '));
      expect(env().autoLog.join('\n'), isNot(contains('Not finished')));
      expect(env().autoLog.join('\n'), isNot(contains('complete!')));
    });

    test('Auto setup says both what failed and what it does not find', () async {
      fakeMachine();
      fakeInstaller(fails: ['git'], unseen: ['code']);
      await ready();

      await notifier().autoSetup();

      expect(env().autoLog.sublist(env().autoLog.length - 3), [
        '',
        startsWith('[WARN] Installed, but not found yet: VSCode. '),
        '[ERROR] Not finished: Git. See the messages above.',
      ]);
      expect(env().autoLog.join('\n'), isNot(contains('complete!')));
    });

    test('Auto setup says both also when a later check fails', () async {
      fakeMachine();
      fakeInstaller(fails: ['git'], unseen: ['python']);
      await ready();
      final works = PythonCheckerService.candidates;
      PythonCheckerService.candidates = () =>
          installs().contains('code') ? throw StateError('no list') : works();

      await notifier().autoSetup();

      expect(installs(), ['git', 'python', 'code']);
      expect(env().autoLog.sublist(env().autoLog.length - 3), [
        startsWith('[ERROR] Stopped, the check failed: '),
        startsWith('[WARN] Installed, but not found yet: Python. '),
        '[ERROR] Not finished: Git. See the messages above.',
      ]);
      expect(env().autoLog.join('\n'), isNot(contains('complete!')));
    });

    // Such as a package that is there, while its last step failed.
    test('Auto setup does not hide an exit code when the program is there',
        () async {
      fakeMachine(installed: ['git', 'python', 'gh', 'docker']);
      answer('pkexec', r': > "$root/code"; exit 100');
      await ready();

      await notifier().autoSetup();

      expect(env().vscodeInstalled, isTrue);
      expect(env().autoLog.last,
          '[ERROR] Not finished: VSCode. See the messages above.');
    });

    test('Auto setup installs nothing when the check fails', () async {
      fakeMachine();
      await ready();
      breakCheck();

      await notifier().autoSetup();

      expect(calls('pkexec'), isEmpty);
      expect(env().autoLog.last,
          allOf(startsWith('[ERROR] Stopped, the check failed: '), contains('no list')));
      expect(env().autoLog.join('\n'), isNot(contains('complete!')));
      expect(env().autoInstalling, isFalse);
    });

    test('Auto setup stops when the check fails on the way', () async {
      fakeMachine();
      fakeInstaller();
      await ready();
      final works = PythonCheckerService.candidates;
      PythonCheckerService.candidates =
          () => installs().isEmpty ? works() : throw StateError('no list');

      await notifier().autoSetup();

      expect(installs(), ['git']);
      expect(env().autoLog.last, startsWith('[ERROR] Stopped, the check failed: '));
      expect(env().autoInstalling, isFalse);
    });

    test('Auto setup is over also when it throws', () async {
      fakeMachine();
      await ready();
      GitService.debugInstallerOverride = (_) => throw StateError('broken');
      addTearDown(() => GitService.debugInstallerOverride = null);

      await expectLater(notifier().autoSetup(), throwsStateError);
      expect(env().autoInstalling, isFalse);
    });

    Future<void> showScreen(WidgetTester tester) async {
      bigScreen(tester);
      await tester.pumpWidget(UncontrolledProviderScope(
          container: container, child: gitApp(const EnvironmentScreen())));
      await pumpUntil(tester, 'check', () => !env().loading);
      await tester.pump();
    }

    testWidgets('screen shows a failed check, not what is missing',
        (tester) async {
      await tester.runAsync(() async {
        fakeMachine(installed: everything);
        breakCheck();
        await showScreen(tester);
        expect(find.textContaining('The check failed'), findsOneWidget);
        expect(find.textContaining('no list'), findsOneWidget);
        expect(find.text('Not installed'), findsNothing);
        expect(find.textContaining('need attention'), findsNothing);

        // The way out is on the same screen.
        PythonCheckerService.candidates = () => [];
        await tester.tap(find.text('Check All'));
        await tester.pump();
        await pumpUntil(tester, 'check', () => !env().loading);
        await tester.pump();
        expect(find.textContaining('The check failed'), findsNothing);
        expect(find.text('Installed'), findsWidgets);
      });
    });

    testWidgets('screen keeps the log of an Auto setup that was stopped',
        (tester) async {
      await tester.runAsync(() async {
        fakeMachine();
        await showScreen(tester);
        breakCheck();
        await tester.tap(find.text('Auto Setup'));
        await pumpUntil(tester, 'end',
            () => !env().autoInstalling && env().autoLog.isNotEmpty);
        await tester.pump();
        expect(gitLog(tester).last, startsWith('[ERROR] Stopped'));
      });
    });

    testWidgets('Git dialog is locked while it installs', (tester) async {
      await tester.runAsync(() async {
        fakeMachine(installed: ['python', 'code', 'gh', 'docker', 'daemon']);
        answer('pkexec', '$hold; : > "\$root/git"');
        await showScreen(tester);
        await tester.tap(find.widgetWithText(FilledButton, 'Install'));
        await tester.pump(const Duration(milliseconds: 400));

        await _staysOpenWhileItRuns(tester);
        await pumpUntil(tester, 'end',
            () => gitLog(tester).contains('[+] Git installed successfully!'));
        // The screen behind it checks again.
        await pumpUntil(tester, 'check', () => env().gitInstalled == true);
        await _escape(tester);
        expect(find.byType(AlertDialog), findsNothing);
      });
    });
  });

  group('dialog', () {
    for (final (result, script, line) in [
      ('works', hold, '[+] VSCode installed successfully!'),
      ('fails', '$hold; exit 100', '[ERROR] Installation failed with exit code 100'),
    ]) {
      testWidgets('of VSCode is locked while it runs, and $result',
          (tester) async {
        await tester.runAsync(() async {
          answer('pkexec', script);
          await openGitDialog(tester, const VscodeInstallDialog());
          await tester.pump(const Duration(milliseconds: 400));

          await _staysOpenWhileItRuns(tester);
          await pumpUntil(tester, 'end', () => gitLog(tester).contains(line));
          await tester.pump();
          expect(find.widgetWithText(FilledButton, 'Install'),
              result == 'works' ? findsNothing : findsOneWidget);
          await _escape(tester);
          expect(find.byType(AlertDialog), findsNothing);
        });
      });
    }

    // Regression test: the log stayed at its first lines, so the error was out of sight.
    testWidgets('of VSCode shows the error at the end of a long log',
        (tester) async {
      await tester.runAsync(() async {
        answer('pkexec', 'seq -f "Unpacking %g" 60; exit 100');
        await openGitDialog(tester, const VscodeInstallDialog());
        await tester.pump(const Duration(milliseconds: 400));
        await tester.tap(find.text('Install'));
        final error =
            find.text('[ERROR] Installation failed with exit code 100');
        await pumpUntil(tester, 'end', () => error.evaluate().isNotEmpty);
        // The log moves there.
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));

        expect(gitLog(tester), contains('Unpacking 60'));
        final box = tester.getRect(find.byType(LogOutput));
        expect(tester.getRect(error).top, greaterThanOrEqualTo(box.top));
        expect(tester.getRect(error).bottom, lessThanOrEqualTo(box.bottom));
      });
    });

    testWidgets('of mkcert is locked while it runs, and shows a failure',
        (tester) async {
      await tester.runAsync(() async {
        answer('mkcert', 'exit 127');
        answer('pkexec', '$hold; exit 100');
        await openGitDialog(tester, NginxInitDialog(onCreated: (_, __) {}));

        await _staysOpenWhileItRuns(tester, button: 'Install mkcert');
        await pumpUntil(
            tester,
            'end',
            () => gitLog(tester)
                .contains('[ERROR] Installation failed with exit code 100'));
        await gitIdle(tester);
        expect(find.text('Install mkcert'), findsOneWidget);
        await _escape(tester);
        expect(find.byType(AlertDialog), findsNothing);
      });
    });

    // mkcert itself is there then, so the dialog can go on.
    testWidgets('of mkcert still says that the CA failed when it goes on',
        (tester) async {
      await tester.runAsync(() async {
        answer('mkcert', r'''
[ -e "$root/mkcert" ] || exit 127
[ "$1" != -install ] || { echo "no certutil" >&2; exit 4; }''');
        answer('pkexec', r': > "$root/mkcert"');
        await openGitDialog(tester, NginxInitDialog(onCreated: (_, __) {}));
        await tester.tap(find.text('Install mkcert'));
        await pumpUntil(
            tester, 'form', () => find.text('ready').evaluate().isNotEmpty);

        expect(gitLog(tester), contains('no certutil'));
        expect(gitLog(tester).last,
            startsWith('[ERROR] The local CA is not installed'));
        await closeGitDialog(tester);
      });
    });
  });
}

Future<void> _escape(WidgetTester tester) async {
  await tester.sendKeyEvent(LogicalKeyboardKey.escape);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

/// Presses [button] of the open dialog, whose installer waits with [hold], tries every
/// way to close it, and lets the installer go on.
Future<void> _staysOpenWhileItRuns(WidgetTester tester,
    {String button = 'Install'}) async {
  await tester.tap(find.descendant(
      of: find.byType(AlertDialog), matching: find.text(button)));
  await pumpUntil(tester, 'installer', () => reached);

  await _escape(tester);
  expect(find.byType(AlertDialog), findsOneWidget);
  // What the back button of the system does.
  await tester.binding.handlePopRoute();
  await tester.pump(const Duration(milliseconds: 400));
  expect(find.byType(AlertDialog), findsOneWidget);
  final close = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byWidgetPredicate((widget) =>
          widget is IconButton && widget.tooltip == 'Close' ||
          widget is TextButton &&
              widget.child is Text &&
              (widget.child! as Text).data == 'Close'));
  expect(close, findsOneWidget);
  expect(
      switch (tester.widget(close)) {
        final IconButton button => button.onPressed,
        final TextButton button => button.onPressed,
        _ => fail('no close button'),
      },
      isNull);
  release();
}
