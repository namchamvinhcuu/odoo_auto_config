// What the user is told after "Start Docker". Regression test for D9: a start that
// failed looked like nothing had happened.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/l10n/app_localizations.dart';
import 'package:odoo_auto_config/providers/environment_provider.dart';
import 'package:odoo_auto_config/providers/settings_provider.dart';
import 'package:odoo_auto_config/screens/environment_screen.dart';
import 'package:odoo_auto_config/screens/settings/docker_tab.dart';
import 'package:odoo_auto_config/services/docker_install_service.dart';
import 'package:odoo_auto_config/widgets/docker_start.dart';

import 'support/git_dialogs.dart';

/// Every result that is a problem, with a part of its message.
const _problems = <(DockerStart, String)>[
  (
    (result: DockerStartResult.denied, detail: ''),
    r'sudo usermod -aG docker $USER',
  ),
  (
    (result: DockerStartResult.failed, detail: 'Unit docker not found.'),
    'could not be started: Unit docker not found.',
  ),
  (
    (result: DockerStartResult.noAnswer, detail: ''),
    'does not answer yet',
  ),
];

const _running = (result: DockerStartResult.running, detail: '');

class _Settings extends SettingsNotifier {
  _Settings(this.start);

  final Future<DockerStart> Function() start;

  @override
  SettingsState build() =>
      const SettingsState(dockerInstalled: true, dockerRunning: false);

  @override
  Future<DockerStart> startDocker() => start();
}

class _Environment extends EnvironmentNotifier {
  _Environment(this.start);

  final Future<DockerStart> Function() start;

  @override
  EnvironmentState build() =>
      const EnvironmentState(dockerInstalled: true, dockerRunning: false);

  @override
  Future<DockerStart> startDocker() async {
    state = state.copyWith(startingDocker: true);
    final result = await start();
    state = state.copyWith(startingDocker: false);
    return result;
  }
}

void main() {
  testWidgets('Docker can be started once at a time on the Environment screen',
      (tester) async {
    var starts = 0;
    final start = Completer<DockerStart>();
    bigScreen(tester);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        environmentProvider.overrideWith(() => _Environment(() {
              starts++;
              return start.future;
            })),
      ],
      child: gitApp(const EnvironmentScreen()),
    ));
    bool enabled() => tester
        .widget<ButtonStyleButton>(find.ancestor(
            of: find.text('Start Docker'),
            matching: find.byWidgetPredicate((w) => w is ButtonStyleButton)))
        .enabled;
    expect(enabled(), isTrue);

    await tester.tap(find.text('Start Docker'));
    await tester.pump();
    expect(find.text('Starting...'), findsOneWidget);
    expect(enabled(), isFalse);
    await tester.tap(find.text('Start Docker'));
    await tester.pump();
    expect(starts, 1);

    start.complete(_problems.last.$1);
    await tester.pump();
    await tester.pump();
    expect(enabled(), isTrue);
  });

  test('only a start that works is no problem, in every language', () {
    for (final locale in AppLocalizations.supportedLocales) {
      final l10n = lookupAppLocalizations(locale);
      expect(dockerStartProblem(l10n, _running), isNull);
      final messages = {
        for (final (start, _) in _problems) dockerStartProblem(l10n, start),
      };
      expect(messages, hasLength(_problems.length));
      expect(messages, everyElement(isNotEmpty));
      expect(messages.join(), contains(r'sudo usermod -aG docker $USER'));
      expect(messages.join(), contains('Unit docker not found.'));
    }
  });

  for (final (name, screen) in [
    ('Docker tab', const DockerTab()),
    ('Environment screen', const EnvironmentScreen()),
  ]) {
    group(name, () {
      late Completer<DockerStart> start;
      late int starts;

      /// Shows the screen, or with [left] what comes after it.
      Future<void> show(WidgetTester tester, {bool left = false}) =>
          tester.pumpWidget(ProviderScope(
            overrides: [
              settingsProvider.overrideWith(() => _Settings(() {
                    starts++;
                    return start.future;
                  })),
              environmentProvider.overrideWith(() => _Environment(() {
                    starts++;
                    return start.future;
                  })),
            ],
            child: gitApp(left ? const Text('elsewhere') : screen),
          ));

      Future<void> press(WidgetTester tester) async {
        start = Completer();
        starts = 0;
        bigScreen(tester);
        await show(tester);
        await tester.pump();
        await tester.tap(find.text('Start Docker'));
        await tester.pump();
        expect(starts, 1);
        expect(find.byType(SnackBar), findsNothing);
      }

      for (final (result, message) in _problems) {
        testWidgets('says ${result.result.name}', (tester) async {
          await press(tester);
          start.complete(result);
          await tester.pump();
          await tester.pump();
          expect(
              find.descendant(
                  of: find.byType(SnackBar), matching: find.textContaining(message)),
              findsOneWidget);
        });
      }

      testWidgets('says nothing when Docker runs', (tester) async {
        await press(tester);
        start.complete(_running);
        await tester.pump();
        await tester.pump();
        expect(find.byType(SnackBar), findsNothing);
      });

      testWidgets('says it also when the user has left', (tester) async {
        await press(tester);
        await show(tester, left: true);
        expect(find.byWidget(screen), findsNothing);
        start.complete(_problems.first.$1);
        await tester.pump();
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(find.textContaining(_problems.first.$2), findsOneWidget);
      });

      testWidgets('does not throw when the app is gone', (tester) async {
        await press(tester);
        await tester.pumpWidget(const SizedBox());
        start.complete(_problems.first.$1);
        await tester.pump();
        expect(tester.takeException(), isNull);
      });
    });
  }
}
