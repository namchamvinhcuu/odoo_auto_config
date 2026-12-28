// The part of `ui_failures_test.dart` that runs in a process of its own, with fakes of
// docker, xdg-open, code and so on first in the PATH, and a temporary HOME.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/providers/docker_status_provider.dart';
import 'package:odoo_auto_config/providers/odoo_servers_provider.dart';
import 'package:odoo_auto_config/screens/home_screen.dart';
import 'package:odoo_auto_config/screens/odoo_projects/odoo_projects_screen.dart';
import 'package:odoo_auto_config/screens/odoo_workspace/odoo_server_log_dialog.dart';
import 'package:odoo_auto_config/screens/odoo_workspace/odoo_workspace_dialog.dart';
import 'package:odoo_auto_config/screens/other_projects/other_projects_screen.dart';
import 'package:odoo_auto_config/screens/settings/nginx_tab.dart';
import 'package:odoo_auto_config/services/git_branch_service.dart';
import 'package:odoo_auto_config/services/odoo_launch_config_service.dart';
import 'package:odoo_auto_config/services/platform_service.dart';
import 'package:path/path.dart' as p;

import 'fake_folder_picker.dart';
import 'fake_odoo.dart' show waitFor;
import 'fake_releases.dart';
import 'fake_tools.dart';
import 'folders.dart';
import 'git_dialogs.dart';
import 'update_home.dart';
import 'widget_io.dart';

/// A server that is ready as soon as it is started.
class _ReadyServers extends RunningServersNotifier {
  @override
  Map<String, OdooServerState> build() => const {};

  @override
  Future<void> launch(String path, OdooLaunchConfig config) async =>
      state = {path: const OdooServerState(status: OdooServerStatus.ready)};
}

void main() {
  setUpAll(loadRoboto);
  requireFakeTools();

  final configFile = File(p.join(Platform.environment['HOME']!, '.config',
      'odoo_auto_config', 'odoo_auto_config.json'));

  void config(Map<String, Object?> content) =>
      fill(configFile.parent.path, {'odoo_auto_config.json': jsonEncode(content)});

  late FakeReleases releases;

  setUp(() async {
    config({});
    releases = await FakeReleases.start()
      ..version = '0.0.1';
  });

  Future<void> show(WidgetTester tester, Widget body,
      {List<Override> overrides = const []}) {
    bigScreen(tester);
    return tester.pumpWidget(
        ProviderScope(overrides: overrides, child: gitApp(body)));
  }

  group('banner', () {
    final banner = find.text(l10n.dockerNotRunningBanner);
    bool shown() => banner.evaluate().isNotEmpty;

    int asked(String command) =>
        calls('docker').where((call) => call == 'docker $command').length;

    /// Like [settle], with a clock that is fast enough for the 10 s of a poll.
    Future<void> until(
        WidgetTester tester, String what, bool Function() done) async {
      for (var i = 0; i < 2000; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)));
        await tester.pump(const Duration(milliseconds: 100));
        if (done()) return;
      }
      fail('Waited too long: $what');
    }

    DockerStatus status(WidgetTester tester) =>
        ProviderScope.containerOf(tester.element(find.byType(HomeScreen)))
            .read(dockerStatusProvider);

    /// One check asks three times while Docker is down.
    Future<void> check(WidgetTester tester) async {
      final before = asked('info');
      HomeScreen.recheckDocker();
      await until(tester, 'three answers', () => asked('info') >= before + 3);
      await settleABit(tester);
    }

    Future<void> dismiss(WidgetTester tester) async {
      await tester.tap(find.text(l10n.dismiss));
      await tester.pump();
      expect(shown(), isFalse);
    }

    testWidgets('stays away after Dismiss while Docker is down', (tester) async {
      fakeMachine(installed: ['docker']);
      await openHome(tester, asksDocker: true);
      await until(tester, 'the banner', shown);
      await until(tester, 'the first check', () => asked('info') == 3);

      // The next question is one of the poll. Dismissed before its answer.
      answer('docker', '''
case "\$1" in
  --version) echo Docker version 27.0 ;;
  *) $hold; echo "Cannot connect to the Docker daemon" >&2; exit 1 ;;
esac''');
      await until(tester, 'the poll', () => reached);
      expect(shown(), isTrue);
      await dismiss(tester);
      release();
      await settleABit(tester);
      expect(shown(), isFalse);

      await check(tester);
      expect(status(tester).running, isFalse);
      expect(shown(), isFalse);
    });

    testWidgets('comes back when Docker has run and stopped again',
        (tester) async {
      fakeMachine(installed: ['docker']);
      await openHome(tester, asksDocker: true);
      await until(tester, 'the first check', () => asked('info') == 3);
      await settleABit(tester);
      await dismiss(tester);

      setState('daemon');
      HomeScreen.recheckDocker();
      await until(
          tester, 'Docker runs', () => status(tester).running == true);
      expect(shown(), isFalse);

      clearState('daemon');
      await check(tester);
      expect(shown(), isTrue);
    });

    testWidgets('a check after Dismiss waits for Docker, then starts nginx',
        (tester) async {
      config({
        'settings': {
          'nginx': {'containerName': 'my_nginx'},
        },
      });
      answer('docker', r'''
case "$1" in
  --version) ;;
  info) [ -e "$root/daemon" ] ;;
  inspect) echo false ;;
  start) ;;
esac''');
      await openHome(tester, asksDocker: true);
      await until(tester, 'the first check', () => asked('info') == 3);
      await settleABit(tester);
      await dismiss(tester);
      await check(tester);

      var seen = false;
      bool hiddenAnd(bool done) {
        seen |= shown();
        return done;
      }

      // More than the check asks, so these are from the poll.
      final before = asked('info');
      await until(tester, 'the poll',
          () => hiddenAnd(asked('info') >= before + 2));
      setState('daemon');
      await until(tester, 'nginx',
          () => hiddenAnd(asked('start my_nginx') == 1));
      await settleABit(tester);
      expect(status(tester).running, isTrue);
      expect(hiddenAnd(seen), isFalse);
    });

    for (final (what, before, change, after) in [
      (
        'removed',
        l10n.dockerNotRunningBanner,
        () => clearState('docker'),
        l10n.dockerNotInstalledBanner,
      ),
      (
        'installed',
        l10n.dockerNotInstalledBanner,
        () => setState('docker'),
        l10n.dockerNotRunningBanner,
      ),
    ]) {
      testWidgets('comes back when Docker was $what', (tester) async {
        fakeMachine(installed: [if (what == 'removed') 'docker']);
        await openHome(tester, asksDocker: true);
        await until(tester, 'the banner', () => shows(before));
        if (what == 'removed') {
          await until(tester, 'the first check', () => asked('info') == 3);
        }
        await settleABit(tester);
        await tester.tap(find.text(l10n.dismiss));
        await tester.pump();
        expect(shows(before), isFalse);

        change();
        HomeScreen.recheckDocker();
        await until(tester, 'the other banner', () => shows(after));
        if (what == 'installed') {
          await until(tester, 'that check', () => asked('info') == 3);
        }
        await settleABit(tester);
      });
    }

    test('a container that does not start is in the log', () async {
      config({
        'settings': {
          'nginx': {'containerName': 'my_nginx'},
        },
      });
      answer('docker', r'''
case "$1" in
  --version|info) ;;
  start) echo "No such container" >&2; exit 1 ;;
  *) echo false ;;
esac''');
      final logged = <String>[];
      final print = debugPrint;
      debugPrint = (message, {wrapWidth}) => logged.add('$message');
      addTearDown(() => debugPrint = print);
      final container = ProviderContainer();
      addTearDown(container.dispose);

      container.read(dockerStatusProvider);
      await waitFor('the log', () => logged.isNotEmpty);

      expect(calls('docker').last, 'docker start my_nginx');
      expect(logged.single,
          allOf(contains('my_nginx'), contains('No such container')));
    });
  });

  group('open', () {
    const folder = '/some folder/a & b';
    const url = 'https://demo.x.test/web?a=1&b=2';

    void breaks(String tool) =>
        answer(tool, 'echo "no handler" >&2; exit 3');

    test('a browser that fails is an exception', () async {
      breaks('xdg-open');
      await expectLater(
          GitBranchService.openInBrowser(url),
          throwsA(isA<ProcessException>()
              .having((e) => e.errorCode, 'errorCode', 3)
              .having((e) => e.message, 'message', 'no handler')));
      expect(calls(), ['xdg-open $url']);
    });

    test('a browser that opens is not', () async {
      answer('xdg-open', 'echo "a warning" >&2');
      await GitBranchService.openInBrowser(url);
      expect(calls(), ['xdg-open $url']);
    });

    for (final (tool, open) in [
      ('code', PlatformService.openInVscode),
      ('xdg-open', PlatformService.openInFileManager),
    ]) {
      test('$tool tells whether the folder was opened', () async {
        breaks(tool);
        expect(await open(folder), isFalse);
        answer(tool, 'echo "a warning" >&2');
        expect(await open(folder), isTrue);
        expect(calls(), ['$tool $folder', '$tool $folder']);
      });
    }

    testWidgets('the user manual', (tester) async {
      breaks('xdg-open');
      await openHome(tester);
      await tester.tap(find.text(l10n.userManual));
      await settle(tester, 'the message', () => shows(l10n.couldNotOpen('')));

      final opened = calls('xdg-open').single.split(' ').last;
      expect(opened, startsWith('https://github.com/'));
      expect(shows(l10n.couldNotOpen(opened)), isTrue);
    });

    testWidgets('the release page', (tester) async {
      releases.version = '99.0.0';
      breaks('xdg-open');
      await openHome(tester);
      final button = find.text(l10n.updateOpenReleasePage);
      await settle(tester, 'the banner', () => button.evaluate().isNotEmpty);
      await tester.tap(button);
      await settle(tester, 'the message',
          () => shows(l10n.couldNotOpen(FakeReleases.page)));

      expect(calls('xdg-open'), ['xdg-open ${FakeReleases.page}']);
    });

    /// A folder of the user, listed in the config.
    late String project;

    setUp(() {
      fakeMachine(installed: ['code']);
      answer('git', 'exit 1');
      project = p.join(toolState.path, 'my demo');
      Directory(project).createSync();
    });

    void listProject({required bool grid}) => config({
          'settings': {
            'gridView': grid,
            'nginx': {'domainSuffix': '.x.test'},
          },
          'projects': [
            {
              'name': 'demo',
              'path': project,
              'httpPort': 8069,
              'longpollingPort': 8072,
              'nginxSubdomain': 'demo',
            },
          ],
          'workspaces': [
            {'name': 'demo', 'path': project, 'type': 'Flutter'},
          ],
        });

    const site = 'https://demo.x.test';

    /// Runs [press] while [tool] is broken, and expects [message] for [target].
    Future<void> expectMessage(WidgetTester tester, String tool, String target,
        String message, Future<void> Function() press) async {
      breaks(tool);
      await press();
      await pumpUntil(tester, 'the message', () => shows(message));
      expect(calls(tool), ['$tool $target']);
      expect(tester.takeException(), isNull);
    }

    Future<void> tapTooltip(WidgetTester tester, String tooltip) async {
      final button = find.byTooltip(tooltip);
      await pumpUntil(
          tester, 'the button $tooltip', () => button.evaluate().isNotEmpty);
      await tester.tap(button);
    }

    testWidgets('a project, in the browser', (tester) async {
      listProject(grid: true);
      await tester.runAsync(() async {
        await show(tester, const OdooProjectsScreen());
        await expectMessage(tester, 'xdg-open', site, l10n.couldNotOpen(site),
            () => tapTooltip(tester, l10n.openInBrowser));
      });
    });

    testWidgets('a project, in the file manager', (tester) async {
      listProject(grid: true);
      await tester.runAsync(() async {
        await show(tester, const OdooProjectsScreen());
        await pumpUntil(tester, 'the project', () => shows('demo'));
        await tester.tap(find.text('demo'), buttons: kSecondaryButton);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        await expectMessage(
            tester,
            'xdg-open',
            project,
            l10n.couldNotOpen(project),
            () => tester.tap(find.text(l10n.openFolder)));
      });
    });

    testWidgets('a project, in VSCode', (tester) async {
      listProject(grid: false);
      await tester.runAsync(() async {
        await show(tester, const OdooProjectsScreen());
        await expectMessage(tester, 'code', project, l10n.couldNotOpenVscode,
            () => tapTooltip(tester, l10n.openInVscode));
      });
    });

    for (final (tool, tooltip, message) in [
      ('code', l10n.openInVscode, (String path) => l10n.couldNotOpenVscode),
      ('xdg-open', l10n.openFolder, l10n.couldNotOpen),
    ]) {
      testWidgets('another project, with $tool', (tester) async {
        listProject(grid: false);
        await tester.runAsync(() async {
          await show(tester, const OtherProjectsScreen());
          await expectMessage(tester, tool, project, message(project),
              () => tapTooltip(tester, tooltip));
        });
      });

      testWidgets('the workspace, with $tool', (tester) async {
        await tester.runAsync(() async {
          await openGitDialog(tester,
              OdooWorkspaceDialog(projectName: 'demo', projectPath: project));
          await expectMessage(tester, tool, project, message(project),
              () => tapTooltip(tester, tooltip));
        });
      });
    }

    group('the site of a server that is ready,', () {
      Future<void> showLog(WidgetTester tester) => show(
          tester,
          OdooServerLogDialog(
            projectName: 'demo',
            projectPath: project,
            nginxSubdomain: 'demo',
            config: OdooLaunchConfig(workingDirectory: project),
          ),
          overrides: [
            runningServersProvider.overrideWith(_ReadyServers.new),
          ]);

      testWidgets('by itself and with the button', (tester) async {
        listProject(grid: true);
        await tester.runAsync(() async {
          await expectMessage(tester, 'xdg-open', site,
              l10n.couldNotOpen(site), () => showLog(tester));
          await tapTooltip(tester, l10n.openInBrowser);
          await pumpUntil(tester, 'the second try',
              () => calls('xdg-open').length == 2);
          expect(calls('xdg-open').last, 'xdg-open $site');
        });
      });

      testWidgets('when the dialog is closed first', (tester) async {
        listProject(grid: true);
        answer('xdg-open', '$hold; : > "\$root/ended"; exit 3');
        await tester.runAsync(() async {
          await showLog(tester);
          await pumpUntil(tester, 'the browser', () => reached);
          await tester.pumpWidget(const SizedBox());
          release();
          await pumpUntil(tester, 'its end', () => stateHas('ended'));
          await Future<void>.delayed(const Duration(milliseconds: 300));
          await tester.pump();
        });
        expect(tester.takeException(), isNull);
      });
    });
  });

  // Regression test for A14/C17: a `setState` or a controller that was used after the
  // user had left the tab.
  group('nginx tab', () {
    late FakeFolderPicker picker;
    late String confDir;

    setUp(() {
      fakeMachine();
      answer('lsof', 'exit 1');
      confDir = p.join(toolState.path, 'nginx', 'conf.d');
      Directory(confDir).createSync(recursive: true);
      picker = FakeFolderPicker(p.dirname(confDir), hold: Completer());
      FilePicker.platform = picker;
    });

    void configured() => config({
          'settings': {
            'nginx': {
              'confDir': confDir,
              'domainSuffix': '.x.test',
              'containerName': 'nginx',
            },
          },
        });

    Future<void> press(WidgetTester tester, Finder button) async {
      await pumpUntil(tester, 'the button', () => button.evaluate().isNotEmpty);
      await tester.tap(button);
      await tester.pump();
    }

    /// The user leaves; then [go], and whatever the tab still does.
    Future<void> leave(WidgetTester tester, [void Function()? go]) async {
      await show(tester, const SizedBox());
      go?.call();
      await savesDone();
      await Future<void>.delayed(const Duration(milliseconds: 300));
      await tester.pump();
      expect(tester.takeException(), isNull);
    }

    testWidgets('left while a folder is chosen for the import', (tester) async {
      await tester.runAsync(() async {
        await show(tester, const NginxTab());
        final before = configFile.readAsStringSync();
        await press(tester, find.text(l10n.nginxImport));
        expect(picker.asked, isTrue);
        await leave(tester, picker.hold!.complete);
        expect(configFile.readAsStringSync(), before);
      });
    });

    testWidgets('left while a folder is chosen in the form', (tester) async {
      configured();
      await tester.runAsync(() async {
        await show(tester, const NginxTab());
        await press(tester, find.byTooltip(l10n.edit));
        await press(tester, find.byIcon(Icons.folder_open));
        expect(picker.asked, isTrue);
        await leave(tester, picker.hold!.complete);
      });
    });

    testWidgets('left while the form is saved', (tester) async {
      configured();
      await tester.runAsync(() async {
        await show(tester, const NginxTab());
        await press(tester, find.byTooltip(l10n.edit));
        await tester.enterText(
            find.widgetWithText(TextField, '.x.test'), '.y.test');
        await tester.tap(find.text(l10n.save));
        await leave(tester);
      });
      expect(configFile.readAsStringSync(), contains('.y.test'));
    });

    testWidgets('a chosen folder is imported', (tester) async {
      await tester.runAsync(() async {
        await show(tester, const NginxTab());
        await press(tester, find.text(l10n.nginxImport));
        picker.hold!.complete();
        await pumpUntil(tester, 'the folder', () => shows(confDir));
        await pumpUntil(tester, 'the end of the port check',
            () => calls('lsof').length >= 2);
        await savesDone();
        await gitIdle(tester);
      });
      expect(configFile.readAsStringSync(), contains(confDir));
    });
  });
}
