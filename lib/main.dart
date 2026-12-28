import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:odoo_auto_config/l10n/app_localizations.dart';
import 'package:odoo_auto_config/providers/locale_provider.dart';
import 'package:odoo_auto_config/providers/odoo_projects_provider.dart';
import 'package:odoo_auto_config/providers/odoo_servers_provider.dart';
import 'package:odoo_auto_config/providers/other_projects_provider.dart';
import 'package:odoo_auto_config/providers/profile_provider.dart';
import 'package:odoo_auto_config/providers/settings_provider.dart';
import 'package:odoo_auto_config/providers/shortcut_provider.dart';
import 'package:odoo_auto_config/providers/theme_provider.dart';
import 'package:odoo_auto_config/providers/venv_provider.dart';
import 'package:odoo_auto_config/screens/home_screen.dart';
import 'package:odoo_auto_config/services/app_shutdown.dart';
import 'package:odoo_auto_config/services/instance_service.dart';
import 'package:odoo_auto_config/services/storage_service.dart';
// TODO: re-enable tray when ready
// import 'package:odoo_auto_config/services/tray_service.dart';
import 'package:window_manager/window_manager.dart';

void main() async {
  // Log uncaught Flutter errors to stderr so we can see crashes
  FlutterError.onError = (details) {
    FlutterError.presentError(details);
    stderr.writeln('FlutterError: ${details.exception}');
    stderr.writeln('${details.stack}');
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    stderr.writeln('Unhandled error: $error');
    stderr.writeln('$stack');
    return true;
  };

  WidgetsFlutterBinding.ensureInitialized();

  // Window manager setup
  await windowManager.ensureInitialized();
  const minSize = Size(800, 600);

  await windowManager.setMinimumSize(minSize);
  await windowManager.setPreventClose(true);

  // Pre-load preferences before runApp
  final container = ProviderContainer();
  await loadPreferences(container);

  // Set window size from loaded preferences
  final windowSize = container.read(themeProvider).windowSize;
  await windowManager.setSize(windowSize.size);
  await windowManager.center();
  await windowManager.show();

  // Multi-instance: register this instance
  await attempt('register this window', InstanceService.register);
  // TODO: re-enable tray when ready
  // final isTrayOwner = await InstanceService.tryAcquireTrayOwnership();
  // if (isTrayOwner) {
  //   await TrayService.init();
  // }

  // Start watching for IPC signals (quit_all for update signaling)
  await attempt(
    'watch for signals',
    () => InstanceService.startWatching(
      onShow: () async {
        await windowManager.show();
        await windowManager.focus();
      },
      onQuitAll: AppShutdown.run,
    ),
  );
  AppShutdown.stopServers =
      container.read(runningServersProvider.notifier).stopAll;

  // Not awaited: it may wait for another instance's config lock, and that must
  // not delay the window.
  unawaited(StorageService.secureExistingConfig());

  // Watch config file for changes from other instances → reload all providers
  await attempt(
    'watch the config',
    () => StorageService.startConfigWatcher(() {
      container.read(themeProvider.notifier).load();
      container.read(localeProvider.notifier).load();
      container.read(shortcutProvider.notifier).load();
      container.read(odooProjectsProvider.notifier).reload();
      container.read(otherProjectsProvider.notifier).reloadList();
      container.read(profileProvider.notifier).refresh();
      container.read(venvProvider.notifier).reload();
      container.read(settingsProvider.notifier).reloadGitAccounts();
    }),
  );

  runApp(
    UncontrolledProviderScope(
      container: container,
      child: const OdooAutoConfigApp(),
    ),
  );
}

/// Runs a step of the start. Never throws: a full disk or a folder of another
/// user must not keep the window from opening.
@visibleForTesting
Future<void> attempt(String what, FutureOr<Object?> Function() step) async {
  try {
    await step();
  } catch (e, s) {
    stderr.writeln('Cannot $what: $e');
    stderr.writeln('$s');
  }
}

/// Never throws: a bad value in the config (a port written as text) must not
/// keep the window from opening. A preference that fails to load keeps its
/// default; the projects screen shows its own error.
@visibleForTesting
Future<void> loadPreferences(ProviderContainer container) => Future.wait([
      attempt('load the theme', container.read(themeProvider.notifier).load),
      attempt('load the locale', container.read(localeProvider.notifier).load),
      attempt(
          'load the shortcuts', container.read(shortcutProvider.notifier).load),
      attempt('load the Odoo projects',
          () => container.read(odooProjectsProvider.future)),
    ]);

class OdooAutoConfigApp extends ConsumerWidget {
  const OdooAutoConfigApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = ref.watch(themeProvider);
    final locale = ref.watch(localeProvider);

    return MaterialApp(
      title: 'Workspace Configuration',
      debugShowCheckedModeBanner: false,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: locale,
      theme: _buildTheme(theme.seedColor, Brightness.light),
      darkTheme: _buildTheme(theme.seedColor, Brightness.dark),
      themeMode: theme.themeMode,
      home: const SelectionArea(child: HomeScreen()),
    );
  }

  static const _buttonCursor = WidgetStatePropertyAll(SystemMouseCursors.click);

  static ThemeData _buildTheme(Color seedColor, Brightness brightness) {
    return ThemeData(
      colorScheme: ColorScheme.fromSeed(
        seedColor: seedColor,
        brightness: brightness,
      ),
      useMaterial3: true,
      inputDecorationTheme: const InputDecorationTheme(
        border: OutlineInputBorder(),
        isDense: true,
      ),
      iconButtonTheme: IconButtonThemeData(
        style: ButtonStyle(mouseCursor: _buttonCursor),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: ButtonStyle(mouseCursor: _buttonCursor),
      ),
      textButtonTheme: TextButtonThemeData(
        style: ButtonStyle(mouseCursor: _buttonCursor),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: ButtonStyle(mouseCursor: _buttonCursor),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ButtonStyle(mouseCursor: _buttonCursor),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(mouseCursor: _buttonCursor),
      ),
    );
  }
}
