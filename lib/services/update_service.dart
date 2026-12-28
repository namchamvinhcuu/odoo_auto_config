import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import 'package:odoo_auto_config/generated/version.dart';
import 'package:odoo_auto_config/services/app_shutdown.dart';
import 'package:odoo_auto_config/services/instance_service.dart';
import 'package:odoo_auto_config/services/update_installer.dart';

class UpdateInfo {
  final String latestVersion;
  final String currentVersion;
  final String? downloadUrl;
  final String? releaseUrl;
  final String? assetName;
  final int? assetSize;

  const UpdateInfo({
    required this.latestVersion,
    required this.currentVersion,
    this.downloadUrl,
    this.releaseUrl,
    this.assetName,
    this.assetSize,
  });

  bool get hasUpdate =>
      _compareVersions(latestVersion, currentVersion) > 0;

  /// False when there is no file for this platform, or the app cannot replace
  /// itself: the user gets the release page then.
  bool get canInstall =>
      downloadUrl != null && UpdateService.installedApp != null;
}

class UpdateService {
  static const _repo = 'namchamvinhcuu/workspace-configuration';

  @visibleForTesting
  static String apiUrl =
      'https://api.github.com/repos/$_repo/releases/latest';

  /// App version from compiled Dart const (lib/generated/version.dart)
  static String getCurrentVersion() => appVersion;

  /// Ask GitHub for the latest release. Throws when that is not possible: it does
  /// not mean that this version is up to date.
  static Future<UpdateInfo> checkForUpdate() async {
    final result = await _run('curl', [
      '-fsSL',
      '--connect-timeout', '15',
      '--max-time', '30',
      '-H', 'Accept: application/vnd.github.v3+json',
      apiUrl,
    ]);
    final json = jsonDecode(result) as Map<String, dynamic>;
    final tagName = (json['tag_name'] ?? '').toString().replaceFirst('v', '');
    if (tagName.isEmpty) throw const FormatException('no tag_name');
    final assets = json['assets'] as List? ?? [];

    // Find correct asset for current platform
    final suffix = _platformAssetSuffix();
    String? downloadUrl;
    String? assetName;
    int? assetSize;
    for (final asset in assets) {
      final name = (asset['name'] ?? '').toString();
      if (name.endsWith(suffix)) {
        downloadUrl = (asset['browser_download_url'] ?? '').toString();
        assetName = name;
        assetSize = asset['size'] as int?;
        break;
      }
    }

    return UpdateInfo(
      latestVersion: tagName,
      currentVersion: getCurrentVersion(),
      downloadUrl: downloadUrl,
      releaseUrl: (json['html_url'] ?? '').toString(),
      assetName: assetName,
      assetSize: assetSize,
    );
  }

  /// The file or folder that a new version replaces. Null when the app came in
  /// another way (.deb, .rpm, a build folder): the user has to update it then.
  static String? get installedApp {
    if (installedAppForTest != null) return installedAppForTest;
    if (Platform.isLinux) return InstanceService.appImagePath;
    final exe = Platform.resolvedExecutable;
    if (Platform.isWindows) return exe;
    // .../Workspace Configuration.app/Contents/MacOS/odoo_auto_config
    final app = p.dirname(p.dirname(p.dirname(exe)));
    return app.endsWith('.app') ? app : null;
  }

  @visibleForTesting
  static String? installedAppForTest;

  /// False for the portable .exe: SmartScreen stops a new one that nobody opened
  /// by hand.
  static bool get opensAgain => !Platform.isWindows || _isWindowsMsix;

  /// Download [info], close every window of the app and let a script replace it
  /// and start it again. When it throws, no window was closed and the app is
  /// untouched.
  static Future<void> install(UpdateInfo info) async {
    final target = await File(installedApp!).resolveSymbolicLinks();
    // Beside the app: a folder that cannot be written to shows now, and the script
    // only has to rename.
    // An MSIX goes to the home folder: Windows keeps what a packaged app writes
    // under AppData (and so the temp folder) hidden from the package installer.
    final parent = Directory(_isWindowsMsix
        ? Platform.environment['USERPROFILE']!
        : p.dirname(target));
    await _deleteOldStaging(parent);
    final staging = await parent.createTemp(_stagingPrefix);
    try {
      final file = p.join(staging.path, p.basename(info.assetName!));
      await _download(info, file);
      final pids = {pid, ...await InstanceService.livePids()};
      if (Platform.isWindows) {
        await UpdateInstaller.startWindows(
          newApp: file,
          target: _isWindowsMsix ? '' : target,
          staging: staging.path,
          pids: pids,
        );
      } else {
        await UpdateInstaller.startUnix(
          newApp: Platform.isMacOS
              ? await _unzipApp(file, staging)
              : await _makeExecutable(file),
          target: target,
          staging: staging.path,
          pids: pids,
        );
      }
    } catch (_) {
      await _delete(staging);
      rethrow;
    }

    // The script waits for the windows from here on.
    try {
      await InstanceService.signalQuitAll();
    } catch (e) {
      debugPrint('[Update] cannot close the other windows: $e');
    }
    await AppShutdown.run();
  }

  static const _stagingPrefix = '.wsc-update-';

  /// A window that was closed during its download leaves its folder behind.
  static Future<void> _deleteOldStaging(Directory parent) async {
    final limit = DateTime.now().subtract(const Duration(hours: 1));
    await for (final entity in parent.list(followLinks: false)) {
      if (entity is Directory &&
          p.basename(entity.path).startsWith(_stagingPrefix) &&
          (await entity.stat()).modified.isBefore(limit)) {
        await _delete(entity);
      }
    }
  }

  static Future<void> _delete(Directory staging) async {
    try {
      await staging.delete(recursive: true);
    } on FileSystemException catch (e) {
      debugPrint('[Update] cannot delete ${staging.path}: $e');
    }
  }

  static Future<void> _download(UpdateInfo info, String filePath) async {
    try {
      await _run('curl', [
        '-fsSL',
        '--connect-timeout', '15',
        '--max-time', '300',
        '-o', filePath,
        info.downloadUrl!,
      ]);
    } on ProcessException catch (e) {
      throw UpdateDownloadException(e.message);
    }
    // A proxy can answer with a page of its own, and that must not replace the app.
    final size = await File(filePath).length();
    if (size != info.assetSize) {
      throw UpdateDownloadException('$size bytes, not ${info.assetSize}');
    }
  }

  static Future<String> _makeExecutable(String filePath) async {
    await _run('chmod', ['+x', filePath]);
    return filePath;
  }

  static Future<String> _unzipApp(String zipPath, Directory staging) async {
    await _run('ditto', ['-xk', zipPath, staging.path]);
    await for (final entity in staging.list()) {
      if (!entity.path.endsWith('.app')) continue;
      // Without quarantine: Gatekeeper would block it.
      await _run('xattr', ['-cr', entity.path]);
      return entity.path;
    }
    throw FileSystemException('No .app in the download', zipPath);
  }

  /// Output of a command. Throws when it fails.
  static Future<String> _run(String command, List<String> args) async {
    final result = await Process.run(
      command,
      args,
      runInShell: false,
      stdoutEncoding: utf8,
    );
    if (result.exitCode != 0) {
      final reason = result.stderr.toString().trim();
      throw ProcessException(
          command, args, reason.isEmpty ? 'failed' : reason, result.exitCode);
    }
    return result.stdout as String;
  }

  /// Detect if running as MSIX package (exe inside WindowsApps folder).
  static bool get _isWindowsMsix {
    if (!Platform.isWindows) return false;
    return Platform.resolvedExecutable.contains('WindowsApps');
  }

  static String _platformAssetSuffix() {
    if (Platform.isLinux) return '.AppImage';
    if (Platform.isMacOS) return '-macOS.zip';
    if (Platform.isWindows) return _isWindowsMsix ? '.msix' : '.exe';
    return '';
  }
}

class UpdateDownloadException implements Exception {
  final String message;

  const UpdateDownloadException(this.message);

  @override
  String toString() => message;
}

/// Compare two semver strings. Returns >0 if a > b, 0 if equal, <0 if a < b
int _compareVersions(String a, String b) {
  final partsA = a.split('.').map((s) => int.tryParse(s) ?? 0).toList();
  final partsB = b.split('.').map((s) => int.tryParse(s) ?? 0).toList();
  final len = partsA.length > partsB.length ? partsA.length : partsB.length;
  for (var i = 0; i < len; i++) {
    final va = i < partsA.length ? partsA[i] : 0;
    final vb = i < partsB.length ? partsB[i] : 0;
    if (va != vb) return va - vb;
  }
  return 0;
}
