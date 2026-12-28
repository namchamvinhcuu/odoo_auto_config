import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'installer.dart';
import 'platform_service.dart';

class PythonVersion {
  final String version;
  final String label;

  const PythonVersion(this.version, this.label);
}

class PythonInstallService {
  static const availableVersions = [
    PythonVersion('3.13', 'Python 3.13'),
    PythonVersion('3.12', 'Python 3.12'),
    PythonVersion('3.11', 'Python 3.11'),
    PythonVersion('3.10', 'Python 3.10'),
  ];

  /// Returns the install command and args for the current platform.
  static ({String executable, List<String> args, String description})
      installCommand(String version) {
    if (PlatformService.isWindows) {
      return (
        executable: 'winget',
        args: [
          'install',
          'Python.Python.$version',
          '--accept-package-agreements',
          '--accept-source-agreements',
        ],
        description: 'winget install Python.Python.$version',
      );
    } else if (PlatformService.isMacOS) {
      return (
        executable: 'brew',
        args: ['install', 'python@$version'],
        description: 'brew install python@$version',
      );
    } else if (PlatformService.isDnf) {
      return (
        executable: 'pkexec',
        args: ['dnf', 'install', '-y', 'python$version'],
        description: 'pkexec dnf install -y python$version',
      );
    } else {
      return (
        executable: 'pkexec',
        args: ['apt', 'install', '-y', 'python$version', 'python$version-venv'],
        description: 'pkexec apt install -y python$version python$version-venv',
      );
    }
  }

  /// Check if winget/brew/pkexec+apt/dnf is available.
  static Future<bool> isPackageManagerAvailable() async {
    try {
      if (PlatformService.isWindows) {
        final result =
            await Process.run('winget', ['--version'], runInShell: true);
        return result.exitCode == 0;
      } else if (PlatformService.isMacOS) {
        final result = await Process.run(
            await PlatformService.brewPath, ['--version'],
            runInShell: true);
        return result.exitCode == 0;
      } else {
        // Linux: need pkexec + (apt or dnf)
        final pkexecResult =
            await Process.run('which', ['pkexec'], runInShell: true);
        return pkexecResult.exitCode == 0 &&
            PlatformService.linuxPackageManager != null;
      }
    } catch (_) {
      return false;
    }
  }

  /// Install Python with real-time output via callback.
  static Future<int> install(
    String version,
    void Function(String line) onOutput,
  ) async {
    return runInstaller(installCommand(version), onOutput,
        done: 'Python $version installed successfully!');
  }

  /// Whether [uninstall] removes the Python at [executablePath] and no other:
  /// the package manager only knows it by its [version] (major.minor).
  ///
  /// Never on Linux, where the desktop and the system tools need Python.
  static bool canUninstall(String executablePath, String version) =>
      PlatformService.isWindows && isFromPythonOrg(executablePath, version) ||
      PlatformService.isMacOS && isFromHomebrew(executablePath, version);

  /// Whether [executablePath] is in a folder of the python.org installer, which
  /// is what winget runs. Conda, Scoop, pyenv and others use other folders.
  @visibleForTesting
  static bool isFromPythonOrg(String executablePath, String version) {
    final folder = 'Python${version.replaceAll('.', '')}';
    return RegExp(
      r'\\(Programs\\Python|Program Files( \((x86|Arm)\))?)\\' +
          folder +
          r'(-32|-arm64)?\\python\.exe$',
      caseSensitive: false,
    ).hasMatch(executablePath);
  }

  @visibleForTesting
  static bool isFromHomebrew(String executablePath, String version) {
    try {
      return File(executablePath)
          .resolveSymbolicLinksSync()
          .contains('/Cellar/python@$version/');
    } on FileSystemException {
      return false;
    }
  }

  /// Returns the uninstall command for the current platform.
  /// [version] should be major.minor (e.g. "3.11").
  static ({String executable, List<String> args, String description})?
      uninstallCommand(String version) {
    if (PlatformService.isWindows) {
      return (
        executable: 'winget',
        args: [
          'uninstall',
          'Python.Python.$version',
          '--accept-source-agreements',
        ],
        description: 'winget uninstall Python.Python.$version',
      );
    } else if (PlatformService.isMacOS) {
      return (
        executable: 'brew',
        args: ['uninstall', 'python@$version'],
        description: 'brew uninstall python@$version',
      );
    }
    return null;
  }

  /// Uninstall Python with real-time output via callback.
  static Future<int> uninstall(
    String version,
    void Function(String line) onOutput,
  ) async {
    final cmd = uninstallCommand(version);
    if (cmd == null) {
      onOutput('[ERROR] Uninstall not supported on this platform');
      return -1;
    }
    return runInstaller(cmd, onOutput,
        done: 'Python $version uninstalled successfully!',
        failed: 'Uninstall failed');
  }
}
