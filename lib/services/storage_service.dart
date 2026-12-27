import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

/// [path] is the config itself, or the copy a save made of it ([movedAside]).
typedef UnreadableConfig = ({String path, bool movedAside});

class StorageService {
  static const _configFileName = 'odoo_auto_config.json';

  // ── Cross-instance config file watcher ──

  static StreamSubscription<FileSystemEvent>? _configWatcher;
  static Timer? _debounceTimer;
  static DateTime _lastWriteTime = DateTime(0);

  /// Start watching the config file for changes from other instances.
  /// [onChange] is called (debounced 500ms) when another instance modifies the file.
  static void startConfigWatcher(void Function() onChange) {
    stopConfigWatcher();
    final dir = Directory(_configDir);
    if (!dir.existsSync()) return;
    // A save renames a temp file onto the config: macOS reports that as a
    // create, other platforms as a move. Older versions modify it in place.
    _configWatcher = dir.watch().listen((event) {
      if (event is FileSystemDeleteEvent) return;
      final changed =
          event is FileSystemMoveEvent ? event.destination : event.path;
      if (changed == null || p.basename(changed) != _configFileName) return;
      // Ignore self-writes (within 1 second of our last write)
      if (DateTime.now().difference(_lastWriteTime).inMilliseconds < 1000) {
        return;
      }
      // Debounce: wait 500ms for rapid writes to settle
      _debounceTimer?.cancel();
      _debounceTimer = Timer(const Duration(milliseconds: 500), onChange);
    });
  }

  /// Stop watching the config file.
  static void stopConfigWatcher() {
    _debounceTimer?.cancel();
    _debounceTimer = null;
    _configWatcher?.cancel();
    _configWatcher = null;
  }

  static String get _configDir {
    final home = Platform.environment['HOME'] ??
        Platform.environment['USERPROFILE'] ??
        '.';
    return p.join(home, '.config', 'odoo_auto_config');
  }

  static String get _configPath => p.join(_configDir, _configFileName);

  static String get _lockPath => p.join(_configDir, '.lock');

  /// Serialize all read-modify-write operations to prevent race conditions.
  /// In-process lock: prevents concurrent async calls within a single process.
  /// Cross-process lock: file-based exclusive lock prevents multiple instances
  /// from corrupting the shared config file.
  static Future<void> _lock = Future.value();
  static const _lockTimeout = Duration(seconds: 10);

  static Future<T> _synchronized<T>(Future<T> Function() fn) {
    final prev = _lock;
    final completer = Completer<T>();
    _lock = completer.future.then((_) {}, onError: (_) {});
    () async {
      await prev;
      try {
        completer.complete(await _withFileLock(fn));
      } catch (e, s) {
        completer.completeError(e, s);
      }
    }();
    return completer.future;
  }

  /// Runs [fn] holding the cross-process lock. The lock is released before the
  /// result is returned: closing the file drops every lock this process holds
  /// on it, which would include the one of the next queued operation.
  static Future<T> _withFileLock<T>(Future<T> Function() fn) async {
    final lockFile = File(_lockPath);
    await lockFile.parent.create(recursive: true);
    // Not FileMode.write: that truncates a file another instance has locked.
    final raf = await lockFile.open(mode: FileMode.append);
    try {
      final waited = Stopwatch()..start();
      while (true) {
        try {
          await raf.lock(FileLock.exclusive); // throws when another holds it
          break;
        } on FileSystemException {
          if (waited.elapsed >= _lockTimeout) rethrow;
          await Future.delayed(const Duration(milliseconds: 50));
        }
      }
      return await fn();
    } finally {
      try {
        await raf.unlock();
      } catch (_) {}
      try {
        await raf.close();
      } catch (_) {}
    }
  }

  /// The config that [_decode] could not read, for the UI to tell the user why
  /// the app looks empty. Null when there is none.
  static final ValueNotifier<UnreadableConfig?> unreadableConfig =
      ValueNotifier(null);

  /// Copies moved aside that the user has not dismissed yet, newest last.
  static final List<UnreadableConfig> _keptCopies = [];

  static const _keptCopyMark = '.corrupt-';

  /// The name the copy at [path] had before it was moved aside.
  static String originalNameOf(String path) {
    final name = p.basename(path);
    final mark = name.lastIndexOf(_keptCopyMark);
    return mark < 0 ? name : name.substring(0, mark);
  }

  /// Stops reporting the copy at [path]; an older one is reported next.
  static void dismissKeptCopy(String path) {
    _keptCopies.removeWhere((copy) => copy.path == path);
    if (unreadableConfig.value?.path == path) {
      unreadableConfig.value = _keptCopies.lastOrNull;
    }
  }

  @visibleForTesting
  static void resetUnreadableConfig() {
    _keptCopies.clear();
    unreadableConfig.value = null;
  }

  static const _listSections = [
    'registered_venvs',
    'profiles',
    'projects',
    'workspaces',
  ];

  /// Throws a [FormatException] when the file is not UTF-8, not JSON, or has a
  /// section of the wrong type. A blank file is an empty config. Values inside a
  /// section are not checked: one bad value must not set the whole file aside.
  static Map<String, dynamic> _decode(List<int> bytes) {
    final content = utf8.decode(bytes);
    if (content.trim().isEmpty) return {};
    final config = jsonDecode(content);
    if (config is! Map<String, dynamic>) {
      throw const FormatException('The config is not a JSON object');
    }
    if (config['settings'] is! Map<String, dynamic>?) {
      throw const FormatException('"settings" is not a JSON object');
    }
    for (final key in _listSections) {
      final section = config[key];
      if (section == null) continue;
      if (section is! List || section.any((e) => e is! Map<String, dynamic>)) {
        throw FormatException('"$key" is not a list of JSON objects');
      }
    }
    return config;
  }

  static Future<Map<String, dynamic>> _readConfig() async {
    final before = unreadableConfig.value;
    final file = File(_configPath);
    if (!await file.exists()) return _readable({});
    try {
      return _readable(_decode(await _retryOnWindows(file.readAsBytes)));
    } on PathNotFoundException {
      return _readable({}); // a save moved it aside after the check above
    } on FormatException {
      // Another instance may be writing the file concurrently, causing a
      // partial/corrupt read.  Wait briefly and retry once.
      await Future.delayed(const Duration(milliseconds: 100));
      try {
        return _readable(_decode(await file.readAsBytes()));
      } on FormatException {
        // Loads do not take the lock: a save may have moved the file aside since
        // it was read, and that newer report must stay.
        if (unreadableConfig.value == before) {
          unreadableConfig.value = (path: file.path, movedAside: false);
        }
        return {};
      } catch (_) {
        return {};
      }
    }
  }

  /// The config is fine again, for example after a manual fix. A copy that was
  /// moved aside still holds the old data, so that report stays or comes back.
  static Map<String, dynamic> _readable(Map<String, dynamic> config) {
    if (unreadableConfig.value?.movedAside == false) {
      unreadableConfig.value = _keptCopies.lastOrNull;
    }
    return config;
  }

  /// Writes a temp file, then renames it onto the config: a crash or a full
  /// disk leaves the previous config intact. Runs under [_synchronized], so one
  /// fixed temp name is enough.
  static Future<void> _writeConfig(Map<String, dynamic> config) async {
    final file = File(_configPath);
    await file.parent.create(recursive: true);
    // Older versions kept a second plain-text copy of the GitHub token here.
    (config['settings'] as Map<String, dynamic>?)?.remove('gitToken');
    // Renaming onto a symlink would replace the link, not its target.
    var target = file.path;
    if (await FileSystemEntity.isLink(target)) {
      if (!await file.exists()) await file.create(); // creates its target
      target = await file.resolveSymbolicLinks();
    }
    final temp = File('$target.tmp');
    try {
      await createPrivateFile(temp.path);
      await temp.writeAsString(
        const JsonEncoder.withIndent('  ').convert(config),
        flush: true,
      );
      await _keepUnreadable(File(target));
      await _retryOnWindows(() {
        _lastWriteTime = DateTime.now(); // Mark self-write to ignore in watcher
        return temp.rename(target);
      });
    } catch (_) {
      try {
        await temp.delete();
      } catch (_) {}
      rethrow;
    }
  }

  /// [_readConfig] treats a config that [_decode] rejects (a typo in a manual
  /// edit, a crash of an older version) as empty, so the save that follows would
  /// wipe it. Moves it aside instead; if that fails, so does the save.
  static Future<void> _keepUnreadable(File file) async {
    if (!await file.exists()) return;
    final bytes = await _retryOnWindows(file.readAsBytes);
    try {
      _decode(bytes);
    } on FormatException {
      final time = DateTime.now().toIso8601String().replaceAll(':', '-');
      final kept = '${file.path}$_keptCopyMark$time';
      await _restrictToOwner(file);
      await _retryOnWindows(() => file.rename(kept));
      _keptCopies.add((path: kept, movedAside: true));
      unreadableConfig.value = _keptCopies.last;
      debugPrint('[StorageService] unreadable config kept as $kept');
    }
  }

  /// Creates [path] empty and readable by the owner only, from its first moment:
  /// a chmod after creation leaves a gap in which another user can open it and
  /// read what is written later. Throws rather than expose the config's tokens
  /// and passwords. Replaceable because tests cannot redirect a process.
  @visibleForTesting
  static Future<void> Function(String path) createPrivateFile =
      _createPrivateFile;

  static Future<void> _createPrivateFile(String path) async {
    if (Platform.isWindows) return;
    // `rm`: someone may still hold a leftover file open. `set -C`: do not reuse
    // a file created in between. `chmod`: a default ACL on a Linux folder
    // overrides the umask.
    const script =
        r'rm -f -- "$1" && umask 077 && set -C && : > "$1" && chmod 600 "$1"';
    final result = await Process.run('sh', ['-c', script, 'sh', path]);
    if (result.exitCode != 0) {
      throw FileSystemException(
          'Cannot create a private file: ${result.stderr}', path);
    }
  }

  /// On Windows a file cannot be opened while another window replaces it, nor
  /// replaced while another window has it open.
  static Future<T> _retryOnWindows<T>(Future<T> Function() fn) async {
    final waited = Stopwatch()..start();
    while (true) {
      try {
        return await fn();
      } on FileSystemException {
        if (!Platform.isWindows || waited.elapsed.inSeconds >= 1) rethrow;
        await Future.delayed(const Duration(milliseconds: 50));
      }
    }
  }

  /// Applies what [_writeConfig] guarantees to a config saved by an older
  /// version, without waiting for the next save. Never throws. Rewrites the
  /// file only to drop the old token copy, so an unreadable config (read as
  /// empty) is left alone.
  static Future<void> secureExistingConfig() async {
    try {
      final file = File(_configPath);
      if (!await file.exists()) return;
      // Usually nothing to do: then do not take the lock at every launch.
      if (!await _isExposed(file) && !_hasOldToken(await _readConfig())) return;
      await _synchronized(() async {
        _lastWriteTime = DateTime.now(); // chmod also triggers the watcher
        await _restrictToOwner(file);
        final config = await _readConfig();
        if (_hasOldToken(config)) await _writeConfig(config);
      });
    } catch (e) {
      debugPrint('[StorageService] cannot secure the existing config: $e');
    }
  }

  static bool _hasOldToken(Map<String, dynamic> config) =>
      (config['settings'] as Map<String, dynamic>?)?.containsKey('gitToken') ??
      false;

  /// Whether users other than the owner have any access to [file].
  static Future<bool> _isExposed(File file) async {
    if (Platform.isWindows) return false;
    const groupAndOthers = 0x3F; // rwxrwx
    return (await file.stat()).mode & groupAndOthers != 0;
  }

  /// For a config saved by an older version; [_writeConfig] always creates a
  /// private file. A failure is only logged: the next save fixes it.
  static Future<void> _restrictToOwner(File file) async {
    if (Platform.isWindows) return;
    try {
      if (!await _isExposed(file)) return;
      final result = await Process.run('chmod', ['600', file.path]);
      if (result.exitCode != 0) {
        debugPrint('[StorageService] chmod 600 ${file.path} failed: ${result.stderr}');
      }
    } catch (e) {
      debugPrint('[StorageService] cannot restrict ${file.path}: $e');
    }
  }

  // ── Registered Venvs ──

  static Future<List<Map<String, dynamic>>> loadRegisteredVenvs() async {
    final config = await _readConfig();
    final list = config['registered_venvs'] as List<dynamic>?;
    return list?.cast<Map<String, dynamic>>() ?? [];
  }

  static Future<void> saveRegisteredVenvs(
      List<Map<String, dynamic>> venvs) =>
    _synchronized(() async {
      final config = await _readConfig();
      config['registered_venvs'] = venvs;
      await _writeConfig(config);
    });

  static Future<void> addRegisteredVenv(Map<String, dynamic> venv) =>
    _synchronized(() async {
      final config = await _readConfig();
      final venvs = (config['registered_venvs'] as List<dynamic>?)
              ?.cast<Map<String, dynamic>>() ??
          [];
      venvs.removeWhere((v) => v['path'] == venv['path']);
      venvs.add(venv);
      config['registered_venvs'] = venvs;
      await _writeConfig(config);
    });

  static Future<void> removeRegisteredVenv(String path) =>
    _synchronized(() async {
      final config = await _readConfig();
      final venvs = (config['registered_venvs'] as List<dynamic>?)
              ?.cast<Map<String, dynamic>>() ??
          [];
      venvs.removeWhere((v) => v['path'] == path);
      config['registered_venvs'] = venvs;
      await _writeConfig(config);
    });

  // ── Profiles ──

  static Future<List<Map<String, dynamic>>> loadProfiles() async {
    final config = await _readConfig();
    final list = config['profiles'] as List<dynamic>?;
    return list?.cast<Map<String, dynamic>>() ?? [];
  }

  static Future<void> saveProfiles(
      List<Map<String, dynamic>> profiles) =>
    _synchronized(() async {
      final config = await _readConfig();
      config['profiles'] = profiles;
      await _writeConfig(config);
    });

  static Future<void> addOrUpdateProfile(Map<String, dynamic> profile) =>
    _synchronized(() async {
      final config = await _readConfig();
      final profiles = (config['profiles'] as List<dynamic>?)
              ?.cast<Map<String, dynamic>>() ??
          [];
      profiles.removeWhere((p) => p['id'] == profile['id']);
      profiles.add(profile);
      config['profiles'] = profiles;
      await _writeConfig(config);
    });

  static Future<void> removeProfile(String id) =>
    _synchronized(() async {
      final config = await _readConfig();
      final profiles = (config['profiles'] as List<dynamic>?)
              ?.cast<Map<String, dynamic>>() ??
          [];
      profiles.removeWhere((p) => p['id'] == id);
      config['profiles'] = profiles;
      await _writeConfig(config);
    });

  // ── Projects ──

  static Future<List<Map<String, dynamic>>> loadProjects() async {
    final config = await _readConfig();
    final list = config['projects'] as List<dynamic>?;
    return list?.cast<Map<String, dynamic>>() ?? [];
  }

  static Future<void> saveProjects(
      List<Map<String, dynamic>> projects) =>
    _synchronized(() async {
      final config = await _readConfig();
      config['projects'] = projects;
      await _writeConfig(config);
    });

  static Future<void> addProject(Map<String, dynamic> project) =>
    _synchronized(() async {
      final config = await _readConfig();
      final projects = (config['projects'] as List<dynamic>?)
              ?.cast<Map<String, dynamic>>() ??
          [];
      projects.removeWhere((p) => p['path'] == project['path']);
      projects.add(project);
      config['projects'] = projects;
      await _writeConfig(config);
    });

  static Future<void> removeProject(String path) =>
    _synchronized(() async {
      final config = await _readConfig();
      final projects = (config['projects'] as List<dynamic>?)
              ?.cast<Map<String, dynamic>>() ??
          [];
      projects.removeWhere((p) => p['path'] == path);
      config['projects'] = projects;
      await _writeConfig(config);
    });

  // ── Workspaces ──

  static Future<List<Map<String, dynamic>>> loadWorkspaces() async {
    final config = await _readConfig();
    final list = config['workspaces'] as List<dynamic>?;
    return list?.cast<Map<String, dynamic>>() ?? [];
  }

  static Future<void> saveWorkspaces(
      List<Map<String, dynamic>> workspaces) =>
    _synchronized(() async {
      final config = await _readConfig();
      config['workspaces'] = workspaces;
      await _writeConfig(config);
    });

  static Future<void> addWorkspace(Map<String, dynamic> workspace) =>
    _synchronized(() async {
      final config = await _readConfig();
      final workspaces = (config['workspaces'] as List<dynamic>?)
              ?.cast<Map<String, dynamic>>() ??
          [];
      workspaces.removeWhere((w) => w['path'] == workspace['path']);
      workspaces.add(workspace);
      config['workspaces'] = workspaces;
      await _writeConfig(config);
    });

  static Future<void> removeWorkspace(String path) =>
    _synchronized(() async {
      final config = await _readConfig();
      final workspaces = (config['workspaces'] as List<dynamic>?)
              ?.cast<Map<String, dynamic>>() ??
          [];
      workspaces.removeWhere((w) => w['path'] == path);
      config['workspaces'] = workspaces;
      await _writeConfig(config);
    });

  // ── Settings ──

  static Future<Map<String, dynamic>> loadSettings() async {
    final config = await _readConfig();
    return (config['settings'] as Map<String, dynamic>?) ?? {};
  }

  /// Get the GitHub token from the default git account.
  /// Returns null if no account or no token configured.
  static Future<String?> getDefaultGitToken() async {
    final settings = await loadSettings();
    final accounts = (settings['gitAccounts'] as List?)
            ?.map((e) => Map<String, dynamic>.from(e as Map))
            .toList() ??
        [];
    if (accounts.isEmpty) return null;
    final defaultName = (settings['defaultGitAccount'] ?? '').toString();
    final account = defaultName.isNotEmpty
        ? accounts.where((a) => a['name'] == defaultName).firstOrNull
        : accounts.first;
    final token = (account?['token'] ?? '').toString();
    return token.isEmpty ? null : token;
  }

  static Future<void> saveSettings(Map<String, dynamic> settings) =>
    _synchronized(() async {
      final config = await _readConfig();
      config['settings'] = settings;
      await _writeConfig(config);
    });

  /// Atomic read-modify-write for settings. Prevents race conditions when
  /// multiple providers update different keys concurrently.
  /// The [update] callback receives the current settings and should modify
  /// the map in-place (add/change keys).
  static Future<void> updateSettings(
      void Function(Map<String, dynamic> settings) update) =>
    _synchronized(() async {
      final config = await _readConfig();
      final settings = (config['settings'] as Map<String, dynamic>?) ?? {};
      update(settings);
      config['settings'] = settings;
      await _writeConfig(config);
    });

  /// Check if a port is already used by another project
  static Future<String?> checkPortConflict(
      int httpPort, int longpollingPort, String? excludePath) async {
    final projects = await loadProjects();
    for (final p in projects) {
      if (excludePath != null && p['path'] == excludePath) continue;
      final name = p['name'] ?? '';
      if (p['httpPort'] == httpPort) {
        return 'HTTP port $httpPort is already used by project "$name"';
      }
      if (p['longpollingPort'] == longpollingPort) {
        return 'Longpolling port $longpollingPort is already used by project "$name"';
      }
      if (p['httpPort'] == longpollingPort) {
        return 'Longpolling port $longpollingPort conflicts with HTTP port of project "$name"';
      }
      if (p['longpollingPort'] == httpPort) {
        return 'HTTP port $httpPort conflicts with longpolling port of project "$name"';
      }
    }
    return null;
  }
}
