import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:odoo_auto_config/models/python_info.dart';
import 'platform_service.dart';

class PythonCheckerService {
  /// Test-only seam: detection runs every Python of the machine.
  @visibleForTesting
  static List<String> Function() candidates =
      () => PlatformService.pythonCandidates;

  Future<List<PythonInfo>> detectAll() async {
    final List<PythonInfo> results = [];
    final seen = <String>{};

    for (final candidate in candidates()) {
      try {
        final info = await checkPython(candidate);
        if (info != null && !seen.contains(info.executablePath)) {
          seen.add(info.executablePath);
          results.add(info);
        }
      } catch (_) {
        // Skip candidates that cause errors
      }
    }

    if (PlatformService.isWindows) {
      try {
        // Collect versions already found via absolute paths
        final seenVersions = results.map((r) => r.version).toSet();
        final pyLauncherResults = await _checkPyLauncher();
        for (final info in pyLauncherResults) {
          // Skip py launcher entries if we already have the same version
          // from an absolute path (py -3.11 is a duplicate of python.exe)
          if (!seen.contains(info.executablePath) &&
              !seenVersions.contains(info.version)) {
            seen.add(info.executablePath);
            results.add(info);
          }
        }
      } catch (_) {}
    }

    // Deduplicate on macOS/Linux:
    // - Remove shim entries when a real binary with same version exists
    // - Remove unversioned (python3) when versioned (python3.12) with same version exists
    if (PlatformService.isMacOS || PlatformService.isLinux) {
      final realEntries = results
          .where((r) => !r.executablePath.contains('/shims/'))
          .map((r) => r.version)
          .toSet();
      results.removeWhere((r) =>
          r.executablePath.contains('/shims/') &&
          realEntries.contains(r.version));

      // Keep versioned binary (python3.12), remove unversioned (python3) duplicate
      final versionedBinVersions = results
          .where((r) => RegExp(r'/python3\.\d+$').hasMatch(r.executablePath))
          .map((r) => r.version)
          .toSet();
      results.removeWhere((r) =>
          r.executablePath.endsWith('/python3') &&
          versionedBinVersions.contains(r.version));
    }

    // Windows: remove py.exe launcher entries if real python.exe exists
    if (PlatformService.isWindows) {
      final realVersions = results
          .where((r) => !r.executablePath.toLowerCase().endsWith('\\py.exe'))
          .map((r) => r.version)
          .toSet();
      results.removeWhere((r) =>
          r.executablePath.toLowerCase().endsWith('\\py.exe') &&
          realVersions.contains(r.version));
    }

    return results;
  }

  /// Check a single Python executable and return its info, or null if invalid.
  Future<PythonInfo?> checkPython(String executable) async {
    // Check if absolute path exists before trying to run it
    if (executable.startsWith('/') || RegExp(r'^[A-Za-z]:\\').hasMatch(executable)) {
      if (!File(executable).existsSync()) return null;
    }

    final versionResult = await _run(executable, ['--version']);
    if (versionResult == null || versionResult.exitCode != 0) return null;

    final versionStr = versionResult.stdout.isNotEmpty
        ? versionResult.stdout
        : versionResult.stderr;
    final version = _parseVersion(versionStr);
    if (version.isEmpty) return null;

    // Get the real path
    String realPath = executable;
    if (PlatformService.isLinux || PlatformService.isMacOS) {
      final whichResult = await _run('which', [executable]);
      if (whichResult != null && whichResult.exitCode == 0) {
        realPath = whichResult.stdout;
      }
    } else if (PlatformService.isWindows) {
      final whereResult = await _run('where', [executable], runInShell: true);
      if (whereResult != null && whereResult.exitCode == 0) {
        realPath = whereResult.stdout.split('\n').first.trim();
      }
    }

    // Check pip
    final pipResult = await _run(executable, ['-m', 'pip', '--version']);
    final hasPip = pipResult != null && pipResult.exitCode == 0;
    String pipVersion = '';
    if (hasPip) {
      pipVersion = _parsePipVersion(pipResult.stdout);
    }

    // Check venv module
    final venvResult = await _run(executable, ['-c', 'import venv']);
    final hasVenv = venvResult != null && venvResult.exitCode == 0;

    return PythonInfo(
      executablePath: realPath,
      version: version,
      hasPip: hasPip,
      pipVersion: pipVersion,
      hasVenv: hasVenv,
    );
  }

  /// Runs a process via shell to avoid native crashes in release mode.
  Future<_SimpleResult?> _run(
    String executable,
    List<String> args, {
    bool runInShell = true,
  }) async {
    try {
      final result = await Process.run(
        executable,
        args,
        runInShell: true,
      );
      return _SimpleResult(
        exitCode: result.exitCode,
        stdout: result.stdout.toString().trim(),
        stderr: result.stderr.toString().trim(),
      );
    } catch (_) {
      return null;
    }
  }

  Future<List<PythonInfo>> _checkPyLauncher() async {
    final result = await _run('py', ['--list'], runInShell: true);
    if (result == null || result.exitCode != 0) return [];

    final List<PythonInfo> results = [];
    final lines = result.stdout.split('\n');
    for (final line in lines) {
      final match = RegExp(r'-V:(\d+\.\d+)').firstMatch(line);
      if (match != null) {
        final ver = match.group(1)!;
        final info = await checkPython('py -$ver');
        if (info != null) results.add(info);
      }
    }
    return results;
  }

  String _parseVersion(String output) {
    final match = RegExp(r'Python (\d+\.\d+\.\d+)').firstMatch(output);
    return match?.group(1) ?? '';
  }

  String _parsePipVersion(String output) {
    final match = RegExp(r'pip (\S+)').firstMatch(output);
    return match?.group(1) ?? '';
  }
}

class _SimpleResult {
  final int exitCode;
  final String stdout;
  final String stderr;
  _SimpleResult({
    required this.exitCode,
    required this.stdout,
    required this.stderr,
  });
}
