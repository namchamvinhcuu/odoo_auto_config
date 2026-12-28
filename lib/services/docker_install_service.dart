import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:odoo_auto_config/models/command_result.dart';
import 'command_runner.dart';
import 'installer.dart';
import 'platform_service.dart';
import 'storage_service.dart';

enum DockerStartResult {
  running,

  /// It runs, but this user may not use it (Linux).
  denied,
  failed,

  /// Started, but it did not answer in time.
  noAnswer,
}

/// [detail]: what the system said when it [DockerStartResult.failed].
typedef DockerStart = ({DockerStartResult result, String detail});

class DockerInstallService {
  /// Check if Docker is installed
  static Future<bool> isInstalled() async {
    try {
      final docker = await PlatformService.dockerPath;
      final result =
          await Process.run(docker, ['--version'], runInShell: true);
      return result.exitCode == 0;
    } catch (_) {
      return false;
    }
  }

  /// Check if Docker daemon is running
  static Future<bool> isRunning() async {
    return (await _state())?.result == DockerStartResult.running;
  }

  /// Get Docker version string
  static Future<String?> getVersion() async {
    try {
      final docker = await PlatformService.dockerPath;
      final result =
          await Process.run(docker, ['--version'], runInShell: true);
      if (result.exitCode == 0) {
        return result.stdout.toString().trim();
      }
    } catch (_) {}
    return null;
  }

  /// Get Docker Compose version string
  static Future<String?> getComposeVersion() async {
    try {
      final docker = await PlatformService.dockerPath;
      final result = await Process.run(
          docker, ['compose', 'version'], runInShell: true);
      if (result.exitCode == 0) {
        return result.stdout.toString().trim();
      }
    } catch (_) {}
    return null;
  }

  @visibleForTesting
  static Duration pollInterval = const Duration(seconds: 2);

  /// Starts Docker and waits up to 30 s until it answers.
  static Future<DockerStart> start() async {
    try {
      final before = await _state();
      if (before?.result == DockerStartResult.running) return before!;
      // Docker Desktop needs no group: `denied` is about the system service,
      // which answers as long as Docker Desktop does not run.
      final desktop = PlatformService.isLinux &&
          (await CommandRunner.run(
                  'systemctl', ['--user', 'start', 'docker-desktop']))
              .isSuccess;
      if (!desktop) {
        if (before != null) return before;
        final error = await _startDaemon();
        if (error != null) {
          return (result: DockerStartResult.failed, detail: error);
        }
      }
      DockerStart? now;
      for (var i = 0; i < 15; i++) {
        await Future.delayed(pollInterval);
        now = await _state();
        if (now?.result == DockerStartResult.running) return now!;
        if (now != null && !desktop) return now;
      }
      return now ?? (result: DockerStartResult.noAnswer, detail: '');
    } catch (e) {
      return (result: DockerStartResult.failed, detail: '$e');
    }
  }

  /// Null when Docker does not run.
  static Future<DockerStart?> _state() async {
    final result =
        await CommandRunner.run(await PlatformService.dockerPath, ['info']);
    if (result.isSuccess) {
      return (result: DockerStartResult.running, detail: '');
    }
    // The service runs, but only root and the group `docker` may use it.
    if (PlatformService.isLinux &&
        result.stderr.contains('permission denied')) {
      return (result: DockerStartResult.denied, detail: '');
    }
    return null;
  }

  /// Returns null, or why it failed.
  /// Trên macOS: đọc `dockerRuntime` từ settings để ưu tiên OrbStack hoặc Docker Desktop
  static Future<String?> _startDaemon() async {
    final CommandResult result;
    if (PlatformService.isWindows) {
      result = await CommandRunner.run(
        'powershell',
        ['-Command', 'Start-Process',
         r'"C:\Program Files\Docker\Docker\Docker Desktop.exe"'],
      );
    } else if (PlatformService.isMacOS) {
      final settings = await StorageService.loadSettings();
      final runtime = (settings['dockerRuntime'] ?? 'orbstack').toString();
      final primary = runtime == 'docker' ? 'Docker' : 'OrbStack';
      final fallback = runtime == 'docker' ? 'OrbStack' : 'Docker';
      final first = await CommandRunner.run('open', ['-a', primary]);
      result = first.isSuccess
          ? first
          : await CommandRunner.run('open', ['-a', fallback]);
    } else {
      result =
          await CommandRunner.run('pkexec', ['systemctl', 'start', 'docker']);
    }
    if (result.isSuccess) return null;
    return result.stderr.isEmpty
        ? 'exit code ${result.exitCode}'
        : result.stderr;
  }

  /// Install command for current platform
  /// [macOsDocker]: 'orbstack' or 'docker' (only used on macOS)
  static ({String executable, List<String> args, String description})
      installCommand({String macOsDocker = 'docker'}) {
    if (PlatformService.isWindows) {
      return (
        executable: 'winget',
        args: [
          'install',
          'Docker.DockerDesktop',
          '--accept-package-agreements',
          '--accept-source-agreements',
        ],
        description: 'winget install Docker.DockerDesktop',
      );
    } else if (PlatformService.isMacOS) {
      final cask = macOsDocker == 'orbstack' ? 'orbstack' : 'docker';
      return (
        executable: 'brew',
        args: ['install', '--cask', cask],
        description: 'brew install --cask $cask',
      );
    } else if (PlatformService.isDnf) {
      return (
        executable: 'pkexec',
        args: [
          'bash',
          '-c',
          'dnf install -y dnf-plugins-core && '
              'dnf config-manager --add-repo https://download.docker.com/linux/fedora/docker-ce.repo && '
              'dnf install -y docker-ce docker-ce-cli containerd.io docker-compose-plugin && '
              'systemctl enable --now docker',
        ],
        description:
            'dnf install docker-ce docker-compose-plugin && systemctl enable docker',
      );
    } else {
      return (
        executable: 'pkexec',
        args: [
          'bash',
          '-c',
          'apt update && apt install -y docker.io docker-compose-v2 && systemctl enable --now docker',
        ],
        description:
            'apt install docker.io docker-compose-v2 && systemctl enable docker',
      );
    }
  }

  /// Check if WSL is installed (Windows only)
  static Future<bool> isWslInstalled() async {
    if (!PlatformService.isWindows) return true;
    try {
      final result =
          await Process.run('wsl', ['--status'], runInShell: true);
      return result.exitCode == 0;
    } catch (_) {
      return false;
    }
  }

  /// Install WSL on Windows (requires elevation via UAC)
  static Future<int> _installWsl(void Function(String line) onOutput) async {
    onOutput('[+] WSL not found. Installing WSL...');
    // Use PowerShell Start-Process -Verb RunAs to elevate
    final exitCode = await runInstaller(
      (
        executable: 'powershell',
        args: [
          '-Command',
          'Start-Process wsl -ArgumentList "--install","--no-distribution" -Verb RunAs -Wait',
        ],
        description: 'wsl --install --no-distribution (Administrator)',
      ),
      onOutput,
      done: 'WSL installed successfully!',
      failed: 'WSL installation failed',
    );
    if (exitCode == 0) {
      onOutput('');
      onOutput('[WARN] Please RESTART your computer, then come back to install Docker.');
    }
    return exitCode;
  }

  /// Install Docker with real-time output
  static Future<int> install(void Function(String line) onOutput,
      {String macOsDocker = 'docker'}) async {
    // Windows: install WSL first if needed
    if (PlatformService.isWindows) {
      final wslOk = await isWslInstalled();
      if (!wslOk) {
        final wslExit = await _installWsl(onOutput);
        // WSL needs restart before Docker can be installed
        return wslExit;
      }
    }

    final exitCode = await runInstaller(
        installCommand(macOsDocker: macOsDocker), onOutput,
        done: 'Docker installed successfully!');
    if (exitCode == 0 &&
        (PlatformService.isMacOS || PlatformService.isWindows)) {
      onOutput('[+] Please open Docker Desktop to start the daemon.');
    }
    return exitCode;
  }
}
