import 'dart:io';

import 'package:flutter/foundation.dart';

/// Spawns and terminates an Odoo server process (`python odoo-bin ...`).
///
/// Pure IO helper — process lifecycle/state is owned by the Riverpod notifier.
/// The process is started in *normal* mode (NOT detached) so stdout/stderr can
/// be streamed to the in-app log and the process can be killed.
class OdooServerService {
  /// Start `python odoo-bin <args>` in [workingDirectory].
  ///
  /// [python] and [odooBin] are absolute paths (resolved from launch.json /
  /// venv), so `runInShell` is `false` on every OS — no shell word-splitting
  /// on paths that may contain spaces, and the exact interpreter is used.
  static Future<Process> start({
    required String python,
    required String odooBin,
    required List<String> args,
    required String workingDirectory,
  }) {
    return Process.start(
      python,
      [odooBin, ...args],
      workingDirectory: workingDirectory,
      runInShell: false,
    );
  }

  /// Terminate the server and any workers it spawned (Odoo prefork).
  ///
  /// `process.kill()` alone only signals the parent, leaving prefork workers
  /// orphaned. Windows uses `taskkill /T` (tree); Unix signals the direct
  /// children and the parent: SIGTERM, then SIGKILL after a short grace period.
  ///
  /// Returns once the process is gone, so its port is free again. Every wait is
  /// bounded: SIGKILL is sent within 3 seconds even when `pgrep` hangs.
  static Future<void> killTree(Process process) async {
    final pid = process.pid;
    if (Platform.isWindows) {
      try {
        await Process.run('taskkill', ['/PID', '$pid', '/T', '/F'],
                runInShell: true)
            .timeout(const Duration(seconds: 2));
      } catch (e) {
        debugPrint('[OdooServerService] taskkill $pid: $e');
        process.kill();
      }
      await _exited(process, const Duration(seconds: 2));
      return;
    }

    // Listed before the parent dies: afterwards they are no longer its children.
    final children = await _childrenOf(pid);
    for (final child in children) {
      Process.killPid(child, ProcessSignal.sigterm);
    }
    process.kill(ProcessSignal.sigterm);

    // Grace period, then force-kill anything still alive.
    if (!await _exited(process, const Duration(milliseconds: 800))) {
      children.addAll(await _childrenOf(pid));
    }
    for (final child in children) {
      Process.killPid(child, ProcessSignal.sigkill);
    }
    process.kill(ProcessSignal.sigkill);
    if (!await _exited(process, const Duration(seconds: 2))) {
      debugPrint('[OdooServerService] process $pid is still alive');
    }
  }

  static Future<Set<int>> _childrenOf(int pid) async {
    try {
      final result =
          await Process.run('pgrep', ['-P', '$pid'], runInShell: false)
              .timeout(const Duration(seconds: 1));
      return result.stdout
          .toString()
          .split('\n')
          .map((line) => int.tryParse(line.trim()))
          .nonNulls
          .toSet();
    } catch (e) {
      debugPrint('[OdooServerService] pgrep $pid: $e');
      return {};
    }
  }

  static Future<bool> _exited(Process process, Duration limit) => process
      .exitCode
      .then((_) => true)
      .timeout(limit, onTimeout: () => false);
}
