import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:odoo_auto_config/models/folder_structure_config.dart';

/// Exception thrown when symlink creation fails due to permissions.
class SymlinkPermissionException implements Exception {
  final String message;
  const SymlinkPermissionException(this.message);
  @override
  String toString() => message;
}

class FolderStructureService {
  Future<List<String>> generate(FolderStructureConfig config) async {
    final logs = <String>[];
    final basePath = config.projectPath;

    // Create base directory
    final existed = await Directory(basePath).exists();
    await _createDir(basePath, logs);

    // Create odoo symlink to source code
    if (config.odooSourcePath.isNotEmpty) {
      try {
        await _createSymlink(
            config.odooSourcePath, p.join(basePath, 'odoo'), logs);
      } on SymlinkPermissionException {
        // Rollback: delete the project directory, only if it was created here
        if (!existed) await _rollback(basePath, logs);
        rethrow;
      }
    }

    if (config.createAddons) {
      await _createDir(p.join(basePath, 'addons'), logs);
    }

    if (config.createThirdPartyAddons) {
      await _createDir(p.join(basePath, 'third_party_addons'), logs);
    }

    // Create filestore directory
    await _createDir(p.join(basePath, 'filestore'), logs);

    return logs;
  }

  Future<void> _createSymlink(
    String target,
    String linkPath,
    List<String> logs,
  ) async {
    final link = Link(linkPath);
    if (await link.exists()) {
      logs.add('[=] Symlink exists: $linkPath -> ${await link.target()}');
      return;
    }
    if (await Directory(linkPath).exists()) {
      logs.add('[WARN] Directory already exists at $linkPath, skipping symlink');
      return;
    }
    try {
      await link.create(target);
      logs.add('[+] Symlink: $linkPath -> $target');
    } on FileSystemException {
      throw const SymlinkPermissionException(
        'Cannot create symlink. On Windows, enable Developer Mode:\n'
        'Settings > System > For developers > Developer Mode → ON\n\n'
        'Or run the app as Administrator.',
      );
    }
  }

  Future<void> _rollback(String basePath, List<String> logs) async {
    try {
      final dir = Directory(basePath);
      if (await dir.exists()) {
        await dir.delete(recursive: true);
        logs.add('[=] Rolled back: deleted $basePath');
      }
    } catch (_) {}
  }

  Future<void> _createDir(String path, List<String> logs) async {
    final dir = Directory(path);
    if (!await dir.exists()) {
      await dir.create(recursive: true);
      logs.add('[+] Created: $path');
    } else {
      logs.add('[=] Exists: $path');
    }
  }
}
