// Regression test cho bug: không tạo được profile cho Odoo 20.
//   (1) Dropdown Odoo version hardcode [14..18] → nay dùng `OdooVersions.supported`
//       (14..20).
//   (2) `ProfileScreen._createOrEdit` đọc venv từ `profileProvider` (snapshot lúc
//       startup) nên venv đăng ký sau đó qua `venvProvider` bị thiếu → nay đọc
//       từ `venvProvider`.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/constants/app_constants.dart';
import 'package:odoo_auto_config/l10n/app_localizations.dart';
import 'package:odoo_auto_config/models/profile.dart';
import 'package:odoo_auto_config/models/venv_info.dart';
import 'package:odoo_auto_config/providers/profile_provider.dart';
import 'package:odoo_auto_config/providers/venv_provider.dart';
import 'package:odoo_auto_config/screens/profile/profile_dialog.dart';
import 'package:odoo_auto_config/screens/profile/profile_screen.dart';

const _venvStale = VenvInfo(
  path: '/venvs/stale_in_profile_state',
  pythonVersion: '3.11.0',
  isValid: true,
  label: 'stale',
);
const _venvNew = VenvInfo(
  path: '/venvs/registered_later',
  pythonVersion: '3.12.0',
  isValid: true,
  label: 'later',
);

/// profileProvider snapshot taken "at startup": only knows [_venvStale].
class _FakeProfileNotifier extends ProfileNotifier {
  @override
  Future<ProfileState> build() async =>
      const ProfileState(profiles: [], venvs: [_venvStale]);
}

/// venvProvider (source of truth): knows both venvs.
class _FakeVenvNotifier extends VenvNotifier {
  @override
  Future<VenvState> build() async =>
      const VenvState(registeredVenvs: [_venvStale, _venvNew]);
}

Widget _app(Widget home, {List<Override> overrides = const []}) =>
    ProviderScope(
      overrides: overrides,
      child: MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: home),
      ),
    );

void main() {
  void bigScreen(WidgetTester tester) {
    tester.view.physicalSize = const Size(1400, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
  }

  group('OdooVersions.supported', () {
    test('contains 19 and 20 and keeps 14..18', () {
      // Arrange / Act
      final v = OdooVersions.supported;

      // Assert
      expect(v, containsAll([14, 15, 16, 17, 18, 19, 20]));
    });

    test('starts at 14 and has no gaps up to latestFor(now)', () {
      // Arrange / Act
      final v = OdooVersions.supported;

      // Assert
      expect(v.first, 14);
      expect(v.last, OdooVersions.latestFor(DateTime.now()));
      expect(v, [for (var i = 14; i <= v.last; i++) i]);
    });
  });

  group('OdooVersions.latestFor', () {
    final cases = <String, (DateTime, int)>{
      '2026-09-30 -> 20 (floor)': (DateTime(2026, 9, 30), 20),
      '2026-10-01 -> 20': (DateTime(2026, 10, 1), 20),
      '2027-09-30 -> 20': (DateTime(2027, 9, 30), 20),
      '2027-10-01 -> 21': (DateTime(2027, 10, 1), 21),
      '2028-10-01 -> 22': (DateTime(2028, 10, 1), 22),
      '2020-01-01 wrong clock -> 20 (floor)': (DateTime(2020, 1, 1), 20),
    };
    cases.forEach((name, c) {
      test(name, () {
        // Arrange / Act / Assert
        expect(OdooVersions.latestFor(c.$1), c.$2);
      });
    });
  });

  group('ProfileDialog Odoo version dropdown', () {
    testWidgets(
        'offers Odoo 20 and returns a Profile with odooVersion 20 '
        '(Fix: cannot create Odoo 20 profile)', (tester) async {
      // Arrange: edit-mode dialog with name + odoo-bin already set (the
      // odoo-bin picker is a native file dialog, not drivable in a widget test).
      bigScreen(tester);
      Profile? result;
      const existing = Profile(
        id: 'p1',
        name: 'my_profile',
        venvPath: '/venvs/stale_in_profile_state',
        odooBinPath: '/src/odoo/odoo-bin',
        odooVersion: 17,
      );
      await tester.pumpWidget(_app(Builder(
        builder: (context) => TextButton(
          onPressed: () async {
            result = await AppDialog.show<Profile>(
              context: context,
              builder: (_) => const ProfileDialog(
                profile: existing,
                venvs: [_venvStale],
              ),
            );
          },
          child: const Text('open'),
        ),
      )));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      // Act: open version dropdown, pick Odoo 20, save
      await tester.tap(find.byType(DropdownButtonFormField<int>));
      await tester.pumpAndSettle();
      expect(find.text('Odoo 19'), findsWidgets);
      final odoo20 = find.text('Odoo 20');
      expect(odoo20, findsWidgets, reason: 'dropdown must offer Odoo 20');
      await tester.tap(odoo20.last);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();

      // Assert
      expect(result, isNotNull);
      expect(result!.odooVersion, 20);
      expect(result!.name, 'my_profile');
      expect(result!.odooBinPath, '/src/odoo/odoo-bin');
    });
  });

  testWidgets(
      'ProfileDialog with a saved odooVersion outside the range (25) renders '
      'without exception and shows Odoo 25', (tester) async {
    // Arrange
    bigScreen(tester);
    const existing = Profile(
      id: 'p25',
      name: 'future',
      venvPath: '/venvs/stale_in_profile_state',
      odooBinPath: '/src/odoo/odoo-bin',
      odooVersion: 25,
    );

    // Act
    await tester.pumpWidget(_app(const ProfileDialog(
      profile: existing,
      venvs: [_venvStale],
    )));
    await tester.pumpAndSettle();

    // Assert
    expect(tester.takeException(), isNull);
    expect(find.text('Odoo 25'), findsOneWidget);
  });

  // Regression test for A17: the project then got a launch.json without a Python.
  group('ProfileDialog without a venv', () {
    const incomplete = Profile(
        id: 'p1', name: 'no venv', venvPath: '', odooBinPath: '/src/odoo-bin');

    /// Opens the dialog, and returns what it was closed with.
    Future<List<Profile?>> open(WidgetTester tester, Profile? profile,
        [List<VenvInfo> venvs = const []]) async {
      bigScreen(tester);
      final results = <Profile?>[];
      await tester.pumpWidget(_app(Builder(
        builder: (context) => TextButton(
          onPressed: () async => results.add(await AppDialog.show<Profile>(
            context: context,
            builder: (_) => ProfileDialog(profile: profile, venvs: venvs),
          )),
          child: const Text('open'),
        ),
      )));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      return results;
    }

    bool enabled(WidgetTester tester, String button) =>
        tester.widget<FilledButton>(find.widgetWithText(FilledButton, button))
            .enabled;

    testWidgets('an Odoo profile cannot be saved', (tester) async {
      await open(tester, incomplete);
      expect(enabled(tester, 'Save'), isFalse);
    });

    testWidgets('an Odoo profile can be saved once there is a venv',
        (tester) async {
      final results = await open(tester, incomplete, const [_venvNew]);
      expect(enabled(tester, 'Save'), isTrue);
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();
      expect(results.single!.venvPath, _venvNew.path);
    });

    testWidgets('an Odoo profile without odoo-bin cannot be saved',
        (tester) async {
      await open(
          tester,
          const Profile(id: 'p1', name: 'x', venvPath: '', odooBinPath: ''),
          const [_venvNew]);
      expect(enabled(tester, 'Save'), isFalse);
    });

    testWidgets('a general profile can be created', (tester) async {
      final results = await open(tester, null);
      await tester.enterText(
          find.widgetWithText(TextField, 'Profile Name'), 'tools');
      await tester.pump();
      expect(enabled(tester, 'Create'), isFalse);

      await tester.tap(find.text('General'));
      await tester.pumpAndSettle();
      expect(enabled(tester, 'Create'), isTrue);
      await tester.tap(find.widgetWithText(FilledButton, 'Create'));
      await tester.pumpAndSettle();

      expect((results.single!.name, results.single!.category),
          ('tools', ProfileCategory.general));
    });
  });

  group('ProfileScreen -> New Profile', () {
    testWidgets(
        'passes ALL venvs from venvProvider, incl. one missing from '
        'profileProvider snapshot (Fix: stale venv list)', (tester) async {
      // Arrange
      bigScreen(tester);
      await tester.pumpWidget(_app(
        const ProfileScreen(),
        overrides: [
          profileProvider.overrideWith(_FakeProfileNotifier.new),
          venvProvider.overrideWith(_FakeVenvNotifier.new),
        ],
      ));
      await tester.pumpAndSettle();

      // Act
      await tester.tap(find.widgetWithText(FilledButton, 'New Profile'));
      await tester.pumpAndSettle();

      // Assert: data handed to the dialog
      final dialog = tester.widget<ProfileDialog>(find.byType(ProfileDialog));
      expect(dialog.venvs.map((v) => v.path),
          [_venvStale.path, _venvNew.path]);

      // Assert: both venvs are selectable in the dropdown
      await tester.tap(find.byType(DropdownButtonFormField<String>));
      await tester.pumpAndSettle();
      expect(find.text('later (${_venvNew.path})'), findsWidgets);
      expect(find.text('stale (${_venvStale.path})'), findsWidgets);
    });
  });
}
