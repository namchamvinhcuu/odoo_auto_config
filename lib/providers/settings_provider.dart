import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:odoo_auto_config/models/python_info.dart';
import 'package:odoo_auto_config/screens/home_screen.dart';
import 'package:odoo_auto_config/services/docker_install_service.dart';
import 'package:odoo_auto_config/services/postgres_service.dart';
import 'package:odoo_auto_config/services/python_checker_service.dart';
import 'package:odoo_auto_config/services/storage_service.dart';

/// Outcome of a change to the git accounts. Only [saved] changed the file.
enum GitAccountResult {
  saved,

  /// Another account already has this name.
  nameTaken,

  /// The account is no longer in the file: another window removed or renamed it.
  missing,

  /// See [SettingsState.gitUnreadable].
  unreadable,
}

class SettingsState {
  // Python
  final List<PythonInfo>? pythonResults;
  final bool pythonLoading;

  // Docker
  final bool? dockerInstalled;
  final bool? dockerRunning;
  final bool startingDocker;
  final String? dockerVersion;
  final String? dockerComposeVersion;

  // PostgreSQL
  final bool? pgInstalled;
  final String? pgVersion;
  final Map<String, String?>? pgTools;
  final List<PgServerInfo>? pgServers;
  final bool pgActionLoading;

  // Git
  final List<Map<String, dynamic>> gitAccounts;
  final String? defaultGitAccount;
  final bool gitLoaded;

  /// The config holds git accounts the app cannot read. They must not be
  /// changed: a save would drop them.
  final bool gitUnreadable;

  const SettingsState({
    this.pythonResults,
    this.pythonLoading = false,
    this.dockerInstalled,
    this.dockerRunning,
    this.startingDocker = false,
    this.dockerVersion,
    this.dockerComposeVersion,
    this.pgInstalled,
    this.pgVersion,
    this.pgTools,
    this.pgServers,
    this.pgActionLoading = false,
    this.gitAccounts = const [],
    this.defaultGitAccount,
    this.gitLoaded = false,
    this.gitUnreadable = false,
  });

  SettingsState copyWith({
    List<PythonInfo>? pythonResults,
    bool? pythonLoading,
    bool? dockerInstalled,
    bool? dockerRunning,
    bool? startingDocker,
    String? dockerVersion,
    String? dockerComposeVersion,
    bool? pgInstalled,
    String? pgVersion,
    Map<String, String?>? pgTools,
    List<PgServerInfo>? Function()? pgServers,
    bool? pgActionLoading,
    List<Map<String, dynamic>>? gitAccounts,
    String? Function()? defaultGitAccount,
    bool? gitLoaded,
    bool? gitUnreadable,
  }) {
    return SettingsState(
      pythonResults: pythonResults ?? this.pythonResults,
      pythonLoading: pythonLoading ?? this.pythonLoading,
      dockerInstalled: dockerInstalled ?? this.dockerInstalled,
      dockerRunning: dockerRunning ?? this.dockerRunning,
      startingDocker: startingDocker ?? this.startingDocker,
      dockerVersion: dockerVersion ?? this.dockerVersion,
      dockerComposeVersion: dockerComposeVersion ?? this.dockerComposeVersion,
      pgInstalled: pgInstalled ?? this.pgInstalled,
      pgVersion: pgVersion ?? this.pgVersion,
      pgTools: pgTools ?? this.pgTools,
      pgServers: pgServers != null ? pgServers() : this.pgServers,
      pgActionLoading: pgActionLoading ?? this.pgActionLoading,
      gitAccounts: gitAccounts ?? this.gitAccounts,
      defaultGitAccount: defaultGitAccount != null
          ? defaultGitAccount()
          : this.defaultGitAccount,
      gitLoaded: gitLoaded ?? this.gitLoaded,
      gitUnreadable: gitUnreadable ?? this.gitUnreadable,
    );
  }
}

class SettingsNotifier extends Notifier<SettingsState> {
  final _pythonChecker = PythonCheckerService();

  @override
  SettingsState build() {
    Future.microtask(() => scanEnvironment());
    return const SettingsState(pythonLoading: true);
  }

  Future<void> scanEnvironment() async {
    state = state.copyWith(pythonLoading: true);
    try {
      final results = await _pythonChecker.detectAll();
      final dInstalled = await DockerInstallService.isInstalled();
      final dRunning =
          dInstalled ? await DockerInstallService.isRunning() : false;
      final dVersion =
          dInstalled ? await DockerInstallService.getVersion() : null;
      final dCompose =
          dInstalled ? await DockerInstallService.getComposeVersion() : null;
      final pgInstalled = await PostgresService.isInstalled();
      final pgVersion =
          pgInstalled ? await PostgresService.getVersion() : null;
      final pgTools = await PostgresService.detectClientTools();

      state = state.copyWith(
        pythonResults: results,
        dockerInstalled: dInstalled,
        dockerRunning: dRunning,
        dockerVersion: dVersion,
        dockerComposeVersion: dCompose,
        pgInstalled: pgInstalled,
        pgVersion: pgVersion,
        pgTools: pgTools,
        pythonLoading: false,
      );
      // Update banner in HomeScreen
      HomeScreen.recheckDocker();
      // Server detection runs separately - don't block main scan
      scanPgServers();
    } catch (e) {
      state = state.copyWith(
        pythonLoading: false,
        dockerInstalled: state.dockerInstalled ?? false,
        pgInstalled: state.pgInstalled ?? false,
      );
    }
  }

  Future<void> scanPgServers() async {
    state = state.copyWith(pgServers: () => null); // show loading
    try {
      final servers = await PostgresService.detectServers();
      state = state.copyWith(pgServers: () => servers);
    } catch (_) {
      state = state.copyWith(pgServers: () => []);
    }
  }

  Future<void> startDocker() async {
    state = state.copyWith(startingDocker: true);
    try {
      await DockerInstallService.startDaemon();
      // Wait for daemon to become ready (retry up to 30s)
      for (var i = 0; i < 15; i++) {
        await Future.delayed(const Duration(seconds: 2));
        if (await DockerInstallService.isRunning()) break;
      }
    } catch (_) {}
    state = state.copyWith(startingDocker: false);
    await scanEnvironment();
  }

  void addPythonResult(PythonInfo info) {
    state = state.copyWith(
      pythonResults: [...?state.pythonResults, info],
    );
  }

  PythonCheckerService get pythonChecker => _pythonChecker;

  // ── Git ──

  Future<void> loadGitAccounts() async {
    if (state.gitLoaded) return;
    await reloadGitAccounts();
  }

  /// Force reload git accounts from disk (used by cross-instance sync).
  Future<void> reloadGitAccounts() async {
    final settings = await StorageService.loadSettings();
    final saved = settings['gitAccounts'];
    if (!_areGitAccounts(saved)) {
      debugPrint('[SettingsProvider] "gitAccounts" is not a list of accounts');
      state = state.copyWith(
        gitAccounts: [],
        defaultGitAccount: () => null,
        gitLoaded: true,
        gitUnreadable: true,
      );
      return;
    }
    final accounts = (saved as List?)
            ?.map((e) => Map<String, dynamic>.from(e as Map))
            .toList() ??
        [];
    _rememberSharedGitNames(accounts);
    final defaultName = (settings['defaultGitAccount'] ?? '').toString();
    state = state.copyWith(
      gitAccounts: accounts,
      defaultGitAccount: () => defaultName.isEmpty ? null : defaultName,
      gitLoaded: true,
      gitUnreadable: false,
    );
  }

  static bool _areGitAccounts(Object? saved) =>
      saved == null || saved is List && saved.every((e) => e is Map);

  static String gitAccountName(Map<String, dynamic> account) =>
      (account['name'] ?? '').toString();

  /// Runs [change] on the accounts and the default name as they are in the file,
  /// which another window may have changed since the last load. It returns the
  /// new default name, or throws a [GitAccountResult] to leave the file alone.
  Future<GitAccountResult> _changeGitAccounts(
      String Function(List<Map<String, dynamic>> accounts, String defaultName)
          change) async {
    var result = GitAccountResult.saved;
    try {
      await StorageService.updateSettings((settings) {
        final saved = settings['gitAccounts'];
        if (!_areGitAccounts(saved)) throw GitAccountResult.unreadable;
        final accounts = [
          for (final account in saved as List? ?? [])
            Map<String, dynamic>.from(account as Map),
        ];
        settings['defaultGitAccount'] = change(
            accounts, (settings['defaultGitAccount'] ?? '').toString());
        settings['gitAccounts'] = accounts;
      });
    } on GitAccountResult catch (refused) {
      result = refused;
    }
    await reloadGitAccounts();
    return result;
  }

  /// Names that two accounts had in any list loaded so far; older versions
  /// allowed that. Kept after one of the two is gone: a row or dialog that is
  /// still open may be about that one.
  final _sharedGitNames = <String>{};

  void _rememberSharedGitNames(List<Map<String, dynamic>> accounts) {
    final seen = <String>{};
    _sharedGitNames.addAll(
        accounts.map(gitAccountName).where((name) => !seen.add(name)));
  }

  /// Where [shown], an account as the screen shows it, is in [accounts]. It may
  /// have changed since, so its name is enough, unless two accounts shared that
  /// name: a guess could cost the other one its token.
  int _indexOfGitAccount(
      List<Map<String, dynamic>> accounts, Map<String, dynamic> shown) {
    _rememberSharedGitNames(accounts);
    var index = accounts.indexWhere((a) => mapEquals(a, shown));
    final name = gitAccountName(shown);
    if (index < 0 && !_sharedGitNames.contains(name)) {
      index = accounts.indexWhere((a) => gitAccountName(a) == name);
    }
    if (index < 0) throw GitAccountResult.missing;
    return index;
  }

  /// Whether the default must move: [name] was the default and no account in
  /// [accounts] has that name any more.
  static bool _defaultIsGone(List<Map<String, dynamic>> accounts,
          String defaultName, String name) =>
      defaultName == name && !accounts.any((a) => gitAccountName(a) == name);

  Future<GitAccountResult> addGitAccount(Map<String, dynamic> account) =>
      _changeGitAccounts((accounts, defaultName) {
        final name = gitAccountName(account);
        if (accounts.any((a) => gitAccountName(a) == name)) {
          throw GitAccountResult.nameTaken;
        }
        accounts.add(account);
        return accounts.length == 1 ? name : defaultName;
      });

  /// Saves only what differs between [shown] and [edited].
  Future<GitAccountResult> editGitAccount(
          Map<String, dynamic> shown, Map<String, dynamic> edited) =>
      _changeGitAccounts((accounts, defaultName) {
        final index = _indexOfGitAccount(accounts, shown);
        final oldName = gitAccountName(shown);
        final newName = gitAccountName(edited);
        if (newName != oldName &&
            accounts.any((a) => gitAccountName(a) == newName)) {
          throw GitAccountResult.nameTaken;
        }
        accounts[index].addAll({
          for (final MapEntry(:key, :value) in edited.entries)
            if (value != (shown[key] ?? '').toString()) key: value,
        });
        return _defaultIsGone(accounts, defaultName, oldName)
            ? newName
            : defaultName;
      });

  Future<GitAccountResult> deleteGitAccount(Map<String, dynamic> shown) =>
      _changeGitAccounts((accounts, defaultName) {
        accounts.removeAt(_indexOfGitAccount(accounts, shown));
        if (!_defaultIsGone(accounts, defaultName, gitAccountName(shown))) {
          return defaultName;
        }
        return accounts.isEmpty ? '' : gitAccountName(accounts.first);
      });

  Future<GitAccountResult> setDefaultGitAccount(String name) =>
      _changeGitAccounts((accounts, _) {
        if (!accounts.any((a) => gitAccountName(a) == name)) {
          throw GitAccountResult.missing;
        }
        return name;
      });

  // ── PostgreSQL actions ──

  Future<void> pgContainerAction(
      String container, Future<bool> Function(String) action) async {
    if (state.pgActionLoading) return;
    state = state.copyWith(pgActionLoading: true);
    await action(container);
    await scanPgServers();
    state = state.copyWith(pgActionLoading: false);
  }

  Future<void> pgLocalStartAction() async {
    if (state.pgActionLoading) return;
    state = state.copyWith(pgActionLoading: true);
    await PostgresService.startLocalService();
    await scanPgServers();
    state = state.copyWith(pgActionLoading: false);
  }
}

final settingsProvider =
    NotifierProvider<SettingsNotifier, SettingsState>(SettingsNotifier.new);
