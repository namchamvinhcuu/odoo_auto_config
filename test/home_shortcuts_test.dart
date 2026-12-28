// Regression test for A7: Ctrl+[ under a dialog changed the tab. That disposed the screen
// that waited for the dialog, so what it had to say about the result was lost.
//
// `HomeScreen` is real, its config is in a temp folder, and the release server is a fake
// that has nothing newer.

@TestOn('linux')
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/models/profile.dart';
import 'package:odoo_auto_config/providers/shortcut_provider.dart';
import 'package:odoo_auto_config/screens/odoo_projects/odoo_projects_screen.dart';
import 'package:odoo_auto_config/screens/profile/profile_dialog.dart';
import 'package:odoo_auto_config/screens/profile/profile_screen.dart';
import 'package:odoo_auto_config/services/shortcut_service.dart';
import 'package:path/path.dart' as p;

import 'support/fake_releases.dart';
import 'support/home_io.dart';
import 'support/redirect_config_io.dart';
import 'support/update_home.dart';
import 'support/widget_io.dart';

/// The real shortcuts, but what they start is only noted: a new window would be this
/// very program, started again.
class _SeenShortcuts extends ShortcutNotifier {
  final seen = <String>[];

  @override
  String? findAction(KeyDownEvent event) {
    final action = super.findAction(event);
    if (action == null) return null;
    seen.add(action);
    return 'nothing';
  }
}

void main() {
  setUpAll(loadRoboto);

  late File config;

  void saveProfiles(List<Profile> profiles) => config.writeAsStringSync(
      jsonEncode({'profiles': [for (final one in profiles) one.toJson()]}));

  setUp(() async {
    (await FakeReleases.start()).version = '0.0.1';
    final temp = tempFolder('home_shortcuts_');
    config = File(p.join(temp, configFileName));
    saveProfiles([
      const Profile(
          id: '1',
          name: 'mine',
          category: ProfileCategory.general,
          venvPath: '',
          odooBinPath: ''),
    ]);
    IOOverrides.global = HomeIO(temp)..checkRedirected();
    addTearDown(() => IOOverrides.global = null);
  });

  /// Whether the app took the key.
  Future<bool> ctrl(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    final taken = await tester.sendKeyEvent(key);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    return taken;
  }

  Future<void> back(WidgetTester tester) =>
      ctrl(tester, LogicalKeyboardKey.bracketLeft);
  Future<void> forward(WidgetTester tester) =>
      ctrl(tester, LogicalKeyboardKey.bracketRight);

  final projects = find.byType(OdooProjectsScreen);
  final profiles = find.byType(ProfileScreen);
  final dialog = find.byType(ProfileDialog);

  Future<void> openProfiles(WidgetTester tester) async {
    await openHome(tester);
    expect(projects, findsOneWidget);
    await tester.tap(find.text(l10n.navProfiles));
    await settle(tester, 'the profile', () => shows('mine'));
  }

  Future<void> edit(WidgetTester tester) async {
    await tester.tap(find.byTooltip(l10n.edit));
    await settle(tester, 'the dialog', () => dialog.evaluate().isNotEmpty);
  }

  testWidgets('Ctrl+[ under a dialog keeps the screen that waits for it',
      (tester) async {
    await openProfiles(tester);
    await edit(tester);
    saveProfiles([]); // another window removes it

    await back(tester);
    expect(profiles, findsOneWidget);
    expect(dialog, findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, l10n.save));
    await settle(tester, 'the answer', () => shows(l10n.entryMissing));
    await tester.pump(const Duration(seconds: 1));
    expect(dialog, findsNothing);

    await back(tester);
    expect(projects, findsOneWidget);
    expect(profiles, findsNothing);
  });

  // The first fix of A7 switched every shortcut off under a dialog.
  testWidgets('the shortcut of New window works under a dialog',
      (tester) async {
    final shortcuts = _SeenShortcuts();
    await openHome(tester,
        overrides: [shortcutProvider.overrideWith(() => shortcuts)]);
    await tester.tap(find.text(l10n.navProfiles));
    await settle(tester, 'the profile', () => shows('mine'));
    await ctrl(tester, LogicalKeyboardKey.keyN);
    expect(shortcuts.seen, [ShortcutActions.newWindow]);

    await edit(tester);
    expect(await ctrl(tester, LogicalKeyboardKey.keyN), isTrue);
    expect(shortcuts.seen, List.filled(2, ShortcutActions.newWindow));

    await back(tester);
    await forward(tester);
    expect(shortcuts.seen, hasLength(2));
    expect(profiles, findsOneWidget);
    expect(dialog, findsOneWidget);
  });

  testWidgets('Ctrl+] under a dialog keeps the screen that waits for it',
      (tester) async {
    await openProfiles(tester);
    await tester.tap(find.text(l10n.navOtherProjects));
    await tester.pump();
    await back(tester);
    await settle(tester, 'the profile', () => shows('mine'));
    await edit(tester);

    await forward(tester);
    expect(profiles, findsOneWidget);
    expect(dialog, findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(dialog, findsNothing);
    await back(tester);
    expect(projects, findsOneWidget);
    await forward(tester);
    expect(profiles, findsOneWidget);
  });
}
