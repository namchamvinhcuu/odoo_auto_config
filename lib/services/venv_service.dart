import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:odoo_auto_config/models/command_result.dart';
import 'package:odoo_auto_config/models/venv_config.dart';
import 'package:odoo_auto_config/models/venv_info.dart';
import 'command_runner.dart';
import 'new_folder.dart';
import 'platform_service.dart';

class VenvService {
  /// Scan a directory for existing venvs (looks for pyvenv.cfg marker file)
  Future<List<VenvInfo>> scanForVenvs(String directory, {int maxDepth = 2}) async {
    final results = <VenvInfo>[];
    final dir = Directory(directory);
    if (!await dir.exists()) return results;

    await _scanDir(dir, results, 0, maxDepth);
    return results;
  }

  Future<void> _scanDir(
    Directory dir,
    List<VenvInfo> results,
    int currentDepth,
    int maxDepth,
  ) async {
    if (currentDepth > maxDepth) return;

    try {
      final cfgFile = File('${dir.path}/pyvenv.cfg');
      if (await cfgFile.exists()) {
        final info = await inspectVenv(dir.path);
        if (info != null) results.add(info);
        return; // Don't scan inside a venv
      }

      await for (final entity in dir.list(followLinks: false)) {
        if (entity is Directory) {
          final name = entity.path.split('/').last.split('\\').last;
          if (name.startsWith('.')) continue; // Skip hidden dirs
          await _scanDir(entity, results, currentDepth + 1, maxDepth);
        }
      }
    } on FileSystemException {
      // Permission denied, skip
    }
  }

  Future<VenvInfo?> inspectVenv(String venvPath) async {
    final pythonExe = PlatformService.venvPython(venvPath);
    final isValid = await File(pythonExe).exists();

    String pythonVersion = '';
    String pipVersion = '';

    if (isValid) {
      final versionResult = await CommandRunner.run(pythonExe, ['--version']);
      if (versionResult.isSuccess) {
        final match = RegExp(r'Python (\S+)').firstMatch(versionResult.stdout);
        pythonVersion = match?.group(1) ?? '';
      }

      final pipResult = await pip(venvPath, ['--version']);
      if (pipResult.isSuccess) {
        final match = RegExp(r'pip (\S+)').firstMatch(pipResult.stdout);
        pipVersion = match?.group(1) ?? '';
      }
    }

    return VenvInfo(
      path: venvPath,
      pythonVersion: pythonVersion,
      pipVersion: pipVersion,
      isValid: isValid,
    );
  }

  /// Throws [FolderTakenException] when the venv folder is in use: `python -m
  /// venv` would keep the old interpreter and report the new version.
  Future<CommandResult> createVenv(VenvConfig config) async {
    if (!NewFolder.isValidName(config.venvName)) {
      throw ArgumentError.value(config.venvName, 'venvName');
    }
    final folder = await NewFolder.claim(config.fullPath);
    final targetDir = Directory(config.targetDirectory);
    if (!await targetDir.exists()) {
      await targetDir.create(recursive: true);
    }

    final result = await CommandRunner.run(
      config.pythonPath,
      ['-m', 'venv', config.fullPath],
    );
    if (!result.isSuccess) {
      // A failed run leaves a part of the venv, and a retry would be refused.
      try {
        await folder.undo();
      } catch (e) {
        debugPrint('[VenvService] could not remove ${config.fullPath}: $e');
      }
    }
    return result;
  }

  /// What `python -m venv`, virtualenv, uv and pip put in a venv, plus files
  /// that tools leave in any folder.
  static final _venvEntries = {
    'bin', 'include', 'lib', 'lib64', 'share', 'etc', //
    if (Platform.isWindows) 'scripts',
    'pyvenv.cfg', '.gitignore', '.lock', 'cachedir.tag', '.ds_store',
  };

  /// What a venv has in `lib`: a project may have a `lib` folder of its own.
  static final _venvLibEntries = Platform.isWindows
      ? RegExp(r'^site-packages$', caseSensitive: false)
      : RegExp(r'^((python|pypy)[\d.]+t?|\.DS_Store)$');

  /// Deletes the venv at [path] and returns null. When the folder is not a venv
  /// or holds anything else, such as the sources of a project, deletes nothing
  /// and returns the names that should not be there (empty: no pyvenv.cfg).
  Future<List<String>?> deleteVenv(String path) async {
    // With a trailing separator a link is followed when it is deleted.
    final dir = Directory(p.normalize(path));
    if (!await dir.exists()) return null;
    if (!await File(p.join(dir.path, 'pyvenv.cfg')).exists()) return const [];
    final others = <String>[];
    await for (final entity in dir.list(followLinks: false)) {
      final name = p.basename(entity.path);
      if (!_venvEntries.contains(name.toLowerCase())) {
        others.add(name);
      } else if (entity is Directory &&
          const {'lib', 'lib64'}.contains(name.toLowerCase())) {
        await for (final child in entity.list(followLinks: false)) {
          final childName = p.basename(child.path);
          if (!_venvLibEntries.hasMatch(childName)) {
            others.add('$name/$childName');
          }
        }
      }
    }
    if (others.isNotEmpty) return others..sort();
    await dir.delete(recursive: true);
    return null;
  }

  /// Runs pip in the venv at [venvPath]. Not `bin/pip`: in a copied or renamed
  /// project that one still starts the Python of the original.
  ///
  /// `-I`: `-m` alone also looks for modules in the working directory, where a
  /// `json.py` of the project would break pip.
  static Future<CommandResult> pip(String venvPath, List<String> args,
          {String? workingDirectory}) =>
      CommandRunner.run(
          PlatformService.venvPython(venvPath), ['-I', '-m', 'pip', ...args],
          workingDirectory: workingDirectory);

  Future<bool> validateVenv(String venvPath) async {
    final pythonPath = PlatformService.venvPython(venvPath);
    return File(pythonPath).exists();
  }

  Future<CommandResult> installRequirements(
    String venvPath,
    String requirementsFile,
  ) async {
    // Pip resolves `-e ./lib` in the file from its working directory.
    return pip(venvPath, ['install', '-r', requirementsFile],
        workingDirectory: p.dirname(requirementsFile));
  }

  Future<CommandResult> installPackage(
    String venvPath,
    String packageName,
  ) async {
    return pip(venvPath, ['install', packageName]);
  }
}
