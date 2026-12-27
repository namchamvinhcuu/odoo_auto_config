import 'dart:io';
import 'package:path/path.dart' as p;

/// The app was asked to create something in a folder that is already in use.
class FolderTakenException implements Exception {
  final String path;

  const FolderTakenException(this.path);

  @override
  String toString() => '$path already exists and is not empty';
}

/// A folder the app is about to fill: it did not exist, or was empty, so
/// everything found in it later was created by the app and [undo] may remove it.
class NewFolder {
  final String path;
  final bool _existed;

  const NewFolder._(this.path, this._existed);

  /// Whether [name], typed by the user, stands for a folder inside the chosen
  /// one. An empty name would be the chosen folder itself.
  static bool isValidName(String name) =>
      name.isNotEmpty &&
      name != '.' &&
      name != '..' &&
      !name.contains(RegExp(r'[/\\]'));

  /// Throws [FolderTakenException] when [path] is a file, a broken link, or
  /// holds anything. Creates nothing.
  static Future<NewFolder> claim(String path) async {
    final parts = p.split(path);
    // `missing/../existing` looks free until `missing` is created.
    if (!p.isAbsolute(path) || parts.contains('..')) {
      throw FileSystemException('Use a full path without ".."', path);
    }
    // With a trailing separator a link is followed when it is deleted.
    final clean = p.joinAll(parts);
    switch (await FileSystemEntity.type(clean)) {
      case FileSystemEntityType.notFound
          when await FileSystemEntity.type(clean, followLinks: false) ==
              FileSystemEntityType.notFound:
        return NewFolder._(clean, false);
      case FileSystemEntityType.directory
          when await Directory(clean).list().every(_isIgnored):
        return NewFolder._(clean, true);
      default:
        throw FolderTakenException(clean);
    }
  }

  /// Removes what was created since [claim], so that a retry can claim again.
  Future<void> undo() async {
    final dir = Directory(path);
    if (!await dir.exists()) return;
    if (!_existed) {
      await dir.delete(recursive: true);
      return;
    }
    await for (final entity in dir.list(followLinks: false)) {
      if (!_isIgnored(entity)) await entity.delete(recursive: true);
    }
  }

  /// Finder writes this file into any folder it shows.
  static bool _isIgnored(FileSystemEntity entity) =>
      p.basename(entity.path) == '.DS_Store';
}
