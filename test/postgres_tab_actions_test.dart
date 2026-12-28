// Regression test for D18: Start, Stop and Restart of a PostgreSQL server showed nothing
// when they failed.
//
// No command runs here: `PostgresService.runCommand` is a fake, and the notifier does not
// look for servers.

@TestOn('linux')
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/models/command_result.dart';
import 'package:odoo_auto_config/providers/settings_provider.dart';
import 'package:odoo_auto_config/screens/settings/postgres_tab.dart';
import 'package:odoo_auto_config/services/postgres_service.dart';

import 'support/git_dialogs.dart';
import 'support/update_home.dart' show l10n, shows;

class _Settings extends SettingsNotifier {
  _Settings(this.server, this.onScan);

  final PgServerInfo server;
  final void Function() onScan;

  @override
  SettingsState build() =>
      SettingsState(pgInstalled: true, pgServers: [server]);

  @override
  Future<void> scanPgServers() async => onScan();
}

PgServerInfo _container({required bool running}) => PgServerInfo(
      source: PgServerSource.docker,
      port: 5432,
      isReady: running,
      containerName: 'my_db',
      containerRunning: running,
    );

const _local = PgServerInfo(
  source: PgServerSource.local,
  port: 5432,
  isReady: false,
  // As it is detected on Linux: not a name that systemctl knows.
  serviceName: 'postgresql (systemd)',
);

void main() {
  late List<String> commands;
  late Future<CommandResult> Function() answer;
  late int scans;
  late void Function() onScan;
  late ProviderContainer container;

  const ok = CommandResult(exitCode: 0, stdout: 'my_db', stderr: '');
  CommandResult failed({String stdout = '', String stderr = ''}) =>
      CommandResult(exitCode: 7, stdout: stdout, stderr: stderr);

  setUp(() {
    commands = [];
    scans = 0;
    onScan = () {};
    final original = PostgresService.runCommand;
    addTearDown(() => PostgresService.runCommand = original);
    PostgresService.runCommand = (executable, args, {workingDirectory}) {
      commands.add([executable, ...args].join(' '));
      return answer();
    };
  });

  void start(PgServerInfo server) {
    container = ProviderContainer(overrides: [
      settingsProvider.overrideWith(() => _Settings(server, () {
            scans++;
            onScan();
          })),
    ]);
    addTearDown(container.dispose);
  }

  Future<void> show(WidgetTester tester, Widget body) =>
      tester.pumpWidget(UncontrolledProviderScope(
          container: container, child: gitApp(body)));

  Future<void> open(WidgetTester tester, PgServerInfo server) async {
    bigScreen(tester);
    start(server);
    await show(tester, const PostgresTab());
  }

  VoidCallback? button(WidgetTester tester, String tooltip) => tester
      .widget<IconButton>(find.ancestor(
          of: find.byTooltip(tooltip), matching: find.byType(IconButton)))
      .onPressed;

  /// Everything here is a microtask, except the frames.
  Future<void> press(WidgetTester tester, String tooltip) async {
    await tester.tap(find.byTooltip(tooltip));
    await tester.pump();
    await tester.pump();
  }

  for (final (what, server, tooltip, command) in [
    ('stop a container', _container(running: true), 'Stop', 'docker stop my_db'),
    (
      'restart a container',
      _container(running: true),
      'Restart',
      'docker restart my_db',
    ),
    (
      'start a container',
      _container(running: false),
      'Start',
      'docker start my_db',
    ),
    (
      'start the local server',
      _local,
      'Start',
      'pkexec systemctl start postgresql',
    ),
  ]) {
    group(what, () {
      testWidgets('shows why it failed, and can be tried again',
          (tester) async {
        final running = Completer<CommandResult>();
        answer = () => running.future;
        await open(tester, server);

        await press(tester, tooltip);
        expect(commands, [command]);
        expect(button(tester, tooltip), isNull);
        expect(find.byType(SnackBar), findsNothing);

        running.complete(failed(stderr: 'the reason'));
        await tester.pump();
        await tester.pump();
        expect(shows(l10n.postgresActionFailed('the reason')), isTrue);
        expect(scans, 1);

        answer = () async => ok;
        await press(tester, tooltip);
        expect(commands, [command, command]);
        expect(scans, 2);
        expect(button(tester, tooltip), isNotNull);
      });

      testWidgets('shows why it failed after the user left the tab',
          (tester) async {
        final running = Completer<CommandResult>();
        answer = () => running.future;
        await open(tester, server);
        await press(tester, tooltip);

        await show(tester, const Text('another tab'));
        expect(find.byType(PostgresTab), findsNothing);
        running.complete(failed(stderr: 'the reason'));
        await tester.pump();
        await tester.pump();

        expect(shows(l10n.postgresActionFailed('the reason')), isTrue);
        expect(tester.takeException(), isNull);
      });

      testWidgets('shows nothing when it works', (tester) async {
        answer = () async => ok;
        await open(tester, server);
        await press(tester, tooltip);

        expect(commands, [command]);
        expect(scans, 1);
        expect(find.byType(SnackBar), findsNothing);
        expect(button(tester, tooltip), isNotNull);
      });
    });
  }

  group('the reason is', () {
    for (final (name, result, reason) in <(
      String,
      Future<CommandResult> Function(),
      String?
    )>[
      ('nothing after a success', () async => ok, null),
      (
        'stderr before stdout',
        () async => failed(stdout: 'progress', stderr: ' denied \n'),
        'denied',
      ),
      (
        'stdout without stderr',
        () async => failed(stdout: ' only here \n', stderr: ' \n'),
        'only here',
      ),
      (
        'the exit code without any output',
        () async => failed(stdout: ' ', stderr: '\n'),
        'exit code 7',
      ),
      (
        'the exception when the command cannot run',
        () => throw StateError('no such program'),
        'Bad state: no such program',
      ),
    ]) {
      test(name, () async {
        answer = result;
        for (final action in [
          () => PostgresService.startContainer('my_db'),
          () => PostgresService.stopContainer('my_db'),
          () => PostgresService.restartContainer('my_db'),
          () => PostgresService.startLocalService('postgresql@16'),
        ]) {
          expect(await action(), reason);
        }
        expect(commands, hasLength(4));
      });
    }
  });

  group('SettingsNotifier.pgAction', () {
    setUp(() => start(_local));

    bool busy() => container.read(settingsProvider).pgActionLoading;

    test('an action that throws leaves it ready for the next one', () async {
      final notifier = container.read(settingsProvider.notifier);

      await expectLater(
          notifier.pgAction(() => throw StateError('boom')), throwsStateError);

      expect(busy(), isFalse);
      expect(await notifier.pgAction(() async => 'why'), 'why');
      expect(scans, 1);
    });

    test('a rescan that throws leaves it ready for the next one', () async {
      final notifier = container.read(settingsProvider.notifier);
      onScan = () => throw StateError('scan');

      await expectLater(notifier.pgAction(() async => null), throwsStateError);

      expect(busy(), isFalse);
    });

    test('a second action does not start while one runs', () async {
      final notifier = container.read(settingsProvider.notifier);
      final first = Completer<String?>();
      final result = notifier.pgAction(() => first.future);

      expect(await notifier.pgAction(() => fail('started')), isNull);
      expect(busy(), isTrue);

      first.complete('why');
      expect(await result, 'why');
      expect(busy(), isFalse);
    });
  });
}
