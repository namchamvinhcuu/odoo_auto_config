import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:odoo_auto_config/models/python_info.dart';
import 'package:odoo_auto_config/services/docker_install_service.dart';
import 'package:odoo_auto_config/services/git_service.dart';
import 'package:odoo_auto_config/services/nginx_service.dart';
import 'package:odoo_auto_config/services/platform_service.dart';
import 'package:odoo_auto_config/services/python_checker_service.dart';
import 'package:odoo_auto_config/services/python_install_service.dart';

class EnvironmentState {
  final bool loading;
  final bool? gitInstalled;
  final String? gitVersion;
  final bool? dockerInstalled;
  final bool? dockerRunning;
  final String? dockerVersion;
  final List<PythonInfo>? pythonResults;
  final bool hasNginxConfig;
  final bool? vscodeInstalled;
  final bool? ghInstalled;
  final bool startingDocker;
  final bool autoInstalling;
  final List<String> autoLog;

  /// Why the last check failed, empty when it did not. The rest is then unknown.
  final String checkError;

  const EnvironmentState({
    this.loading = false,
    this.gitInstalled,
    this.gitVersion,
    this.dockerInstalled,
    this.dockerRunning,
    this.dockerVersion,
    this.pythonResults,
    this.hasNginxConfig = false,
    this.vscodeInstalled,
    this.ghInstalled,
    this.startingDocker = false,
    this.autoInstalling = false,
    this.autoLog = const [],
    this.checkError = '',
  });

  EnvironmentState copyWith({
    bool? loading,
    bool? gitInstalled,
    String? gitVersion,
    bool? dockerInstalled,
    bool? dockerRunning,
    String? dockerVersion,
    List<PythonInfo>? pythonResults,
    bool? hasNginxConfig,
    bool? vscodeInstalled,
    bool? ghInstalled,
    bool? startingDocker,
    bool? autoInstalling,
    List<String>? autoLog,
    String? checkError,
  }) {
    return EnvironmentState(
      loading: loading ?? this.loading,
      gitInstalled: gitInstalled ?? this.gitInstalled,
      gitVersion: gitVersion ?? this.gitVersion,
      dockerInstalled: dockerInstalled ?? this.dockerInstalled,
      dockerRunning: dockerRunning ?? this.dockerRunning,
      dockerVersion: dockerVersion ?? this.dockerVersion,
      pythonResults: pythonResults ?? this.pythonResults,
      hasNginxConfig: hasNginxConfig ?? this.hasNginxConfig,
      vscodeInstalled: vscodeInstalled ?? this.vscodeInstalled,
      ghInstalled: ghInstalled ?? this.ghInstalled,
      startingDocker: startingDocker ?? this.startingDocker,
      autoInstalling: autoInstalling ?? this.autoInstalling,
      autoLog: autoLog ?? this.autoLog,
      checkError: checkError ?? this.checkError,
    );
  }
}

/// Return value from autoSetup when Windows needs restart for WSL
enum AutoSetupResult { done, needsRestart }

class EnvironmentNotifier extends Notifier<EnvironmentState> {
  final _pythonChecker = PythonCheckerService();

  @override
  EnvironmentState build() {
    Future.microtask(() => checkAll());
    return const EnvironmentState(loading: true);
  }

  Future<void> checkAll() async {
    state = state.copyWith(loading: true);
    try {
      final results = await Future.wait([
        GitService.isInstalled(),
        GitService.getVersion(),
        DockerInstallService.isInstalled(),
        _pythonChecker.detectAll(),
        PlatformService.isVscodeInstalled(),
        NginxService.loadSettings(),
        PlatformService.isGhInstalled(),
      ]);

      final gitOk = results[0] as bool;
      final gitVer = results[1] as String?;
      final dockerOk = results[2] as bool;
      final pyResults = results[3] as List<PythonInfo>;
      final vsOk = results[4] as bool;
      final nginx = results[5] as Map<String, dynamic>;
      final ghOk = results[6] as bool;

      final dockerRunning =
          dockerOk ? await DockerInstallService.isRunning() : false;
      final dockerVer =
          dockerOk ? await DockerInstallService.getVersion() : null;

      state = state.copyWith(
        loading: false,
        gitInstalled: gitOk,
        gitVersion: gitVer,
        dockerInstalled: dockerOk,
        dockerRunning: dockerRunning,
        dockerVersion: dockerVer,
        pythonResults: pyResults,
        vscodeInstalled: vsOk,
        ghInstalled: ghOk,
        hasNginxConfig: (nginx['confDir'] ?? '').toString().isNotEmpty,
        checkError: '',
      );
    } catch (e) {
      // Not "not installed": Auto setup would install it again.
      debugPrint('[EnvironmentNotifier] check failed: $e');
      state = state.copyWith(loading: false, checkError: '$e');
    }
  }

  Future<DockerStart> startDocker() async {
    state = state.copyWith(startingDocker: true);
    final result = await DockerInstallService.start();
    await checkAll();
    state = state.copyWith(startingDocker: false);
    return result;
  }

  /// Returns [AutoSetupResult.needsRestart] if Windows needs restart for WSL.
  Future<AutoSetupResult> autoSetup() async {
    state = state.copyWith(autoInstalling: true, autoLog: []);
    try {
      return await _autoSetup();
    } finally {
      state = state.copyWith(autoInstalling: false);
    }
  }

  Future<AutoSetupResult> _autoSetup() async {
    void log(String line) {
      state = state.copyWith(autoLog: [...state.autoLog, line]);
    }

    final failed = <String>[];
    // On Windows the app keeps the PATH it was started with, and on macOS the
    // installer of Git is a window that is still open.
    final notSeenYet = <String>[];

    /// Returns false when nothing is known any more.
    Future<bool> step(
      String name,
      bool Function() installed,
      Future<int> Function(void Function(String line) log) install,
    ) async {
      if (!installed()) {
        log('');
        log('━━━ $name ━━━');
        final exitCode = await install(log);
        await checkAll();
        if (state.checkError.isNotEmpty) return false;
        if (exitCode != 0) {
          failed.add(name);
        } else if (!installed()) {
          notSeenYet.add(name);
        }
      }
      return true;
    }

    await checkAll();
    var known = state.checkError.isEmpty &&
        await step('Git', () => state.gitInstalled == true,
            GitService.install) &&
        await step('Python', () => state.pythonResults?.isNotEmpty == true,
            (log) => PythonInstallService.install('3.11', log)) &&
        await step('VSCode', () => state.vscodeInstalled == true,
            PlatformService.installVscode) &&
        await step('GitHub CLI', () => state.ghInstalled == true,
            PlatformService.installGh);
    var needsRestart = false;
    if (known) {
      if (PlatformService.isWindows &&
          state.dockerInstalled != true &&
          !await DockerInstallService.isWslInstalled()) {
        log('');
        log('━━━ Docker ━━━');
        // This only installs WSL.
        needsRestart = await DockerInstallService.install(log) == 0;
        if (!needsRestart) failed.add('Docker');
      } else {
        known = await step('Docker', () => state.dockerInstalled == true,
            DockerInstallService.install);
      }
    }

    log('');
    if (!known) {
      log('[ERROR] Stopped, the check failed: ${state.checkError}');
    } else if (failed.isEmpty && notSeenYet.isEmpty && !needsRestart) {
      log('[+] Auto setup complete!');
    }
    if (notSeenYet.isNotEmpty) {
      log('[WARN] Installed, but not found yet: ${notSeenYet.join(', ')}. Finish '
          'any open installer window, restart this app and check again.');
    }
    if (failed.isNotEmpty) {
      log('[ERROR] Not finished: ${failed.join(', ')}. See the messages above.');
    }
    return needsRestart ? AutoSetupResult.needsRestart : AutoSetupResult.done;
  }
}

final environmentProvider =
    NotifierProvider<EnvironmentNotifier, EnvironmentState>(
        EnvironmentNotifier.new);
