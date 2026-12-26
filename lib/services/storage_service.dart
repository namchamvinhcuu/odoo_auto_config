import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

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
    _configWatcher = dir.watch(events: FileSystemEvent.modify).listen((event) {
      if (!event.path.endsWith(_configFileName)) return;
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

  static Future<Map<String, dynamic>> _readConfig() async {
    final file = File(_configPath);
    if (!await file.exists()) return {};
    final content = await file.readAsString();
    if (content.isEmpty) return {};
    try {
      return jsonDecode(content) as Map<String, dynamic>;
    } on FormatException {
      // Another instance may be writing the file concurrently, causing a
      // partial/corrupt read.  Wait briefly and retry once.
      await Future.delayed(const Duration(milliseconds: 100));
      try {
        final retry = await file.readAsString();
        if (retry.isEmpty) return {};
        return jsonDecode(retry) as Map<String, dynamic>;
      } catch (_) {
        return {};
      }
    }
  }

  static Future<void> _writeConfig(Map<String, dynamic> config) async {
    final file = File(_configPath);
    await file.parent.create(recursive: true);
    // Older versions kept a second plain-text copy of the GitHub token here.
    (config['settings'] as Map<String, dynamic>?)?.remove('gitToken');
    _lastWriteTime = DateTime.now(); // Mark self-write to ignore in watcher
    await _restrictToOwner(file);
    await file.writeAsString(
      const JsonEncoder.withIndent('  ').convert(config),
    );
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

  /// The config holds tokens and database passwords in plain text. Runs before
  /// the write so they never land in a file other users can read. A failure is
  /// only logged: saving matters more.
  static Future<void> _restrictToOwner(File file) async {
    if (Platform.isWindows) return;
    try {
      if (!await file.exists()) await file.create();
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
