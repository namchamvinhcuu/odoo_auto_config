import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:odoo_auto_config/models/json_values.dart';
import 'package:path/path.dart' as p;

/// [path] is the config itself, or the copy a save made of it ([movedAside]).
typedef UnreadableConfig = ({String path, bool movedAside});

/// Result of [StorageService.patchEntry]. Only [patched] changed the file.
enum PatchResult {
  patched,

  /// The entry is no longer in the file: another window removed it.
  missing,

  /// Another entry already has the new key.
  conflict,
}

class StorageService {
  static const _configFileName = 'odoo_auto_config.json';

  // ── Cross-instance config file watcher ──

  static StreamSubscription<FileSystemEvent>? _configWatcher;
  static Timer? _debounceTimer;

  /// The config as this window knows it: its last own write, or the content at
  /// the last [startConfigWatcher] callback or start. Ordinary loads must not
  /// change it: they refresh one provider, not the whole window.
  static List<int>? _knownContent;

  /// A load or save read something other than [_knownContent]. Part of the window
  /// may show it, so the next event must reload even if the file is back to
  /// [_knownContent] by then.
  static bool _sawOtherContent = false;

  /// Saves queued or running.
  static int _pendingSaves = 0;

  /// Start watching the config file for changes from other instances.
  /// [onChange] is called (debounced 500ms) when the file holds something this
  /// window did not write itself, or cannot be read.
  static void startConfigWatcher(void Function() onChange) {
    stopConfigWatcher();
    final dir = Directory(_configDir);
    if (!dir.existsSync()) return;
    _knownContent = _readContentSync();
    _sawOtherContent = false;
    // A save renames a temp file onto the config: macOS reports that as a
    // create, other platforms as a move. Older versions modify it in place.
    _configWatcher = dir.watch().listen((event) {
      if (event is FileSystemDeleteEvent) return;
      final changed =
          event is FileSystemMoveEvent ? event.destination : event.path;
      if (changed == null || p.basename(changed) != _configFileName) return;
      // Debounce: wait 500ms for rapid writes to settle
      _debounceTimer?.cancel();
      _debounceTimer = Timer(const Duration(milliseconds: 500), () {
        final content = _readContentSync();
        if (content != null &&
            !_sawOtherContent &&
            listEquals(content, _knownContent)) {
          return; // our own save
        }
        _knownContent = content;
        // The loads that follow may read the file before a running save replaces
        // it: then load once more after that save.
        _sawOtherContent = _pendingSaves > 0;
        onChange();
      });
    });
  }

  static List<int>? _readContentSync() {
    try {
      return File(_configPath).readAsBytesSync();
    } on FileSystemException {
      return null;
    }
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

  /// Why the last save failed, for the UI: most callers do not wait for their
  /// save. The next save that succeeds clears it.
  static final ValueNotifier<Object?> lastSaveError = ValueNotifier(null);

  /// A failure to read, lock or write is also put in [lastSaveError] unless
  /// [report] is false. An error thrown by a caller's own check is not.
  static Future<T> _synchronized<T>(Future<T> Function() fn,
      {bool report = true}) {
    final prev = _lock;
    final completer = Completer<T>();
    _lock = completer.future.then((_) {}, onError: (_) {});
    _pendingSaves++;
    () async {
      await prev;
      try {
        completer.complete(await _withFileLock(fn));
      } catch (e, s) {
        if (report && e is IOException) {
          debugPrint('[StorageService] save failed: $e');
          lastSaveError.value = e;
        }
        completer.completeError(e, s);
      } finally {
        _pendingSaves--;
      }
    }();
    return completer.future;
  }

  /// Completes when no save of this window is running or waiting.
  static Future<void> pendingSaves() async {
    while (_pendingSaves > 0) {
      await _lock;
    }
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

  /// The config is there but cannot be read, so every load gives an empty list.
  static bool get isConfigUnreadable =>
      unreadableConfig.value?.movedAside == false;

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
    Future<List<int>> read() async {
      final bytes = await _retryOnWindows(file.readAsBytes);
      if (!listEquals(bytes, _knownContent)) _sawOtherContent = true;
      return bytes;
    }

    if (!await file.exists()) return _missingConfig();
    try {
      return _readable(_decode(await read()));
    } on PathNotFoundException {
      return _missingConfig(); // a save moved it aside after the check above
    } on FormatException {
      // Another instance may be writing the file concurrently, causing a
      // partial/corrupt read.  Wait briefly and retry once.
      await Future.delayed(const Duration(milliseconds: 100));
      try {
        return _readable(_decode(await read()));
      } on PathNotFoundException {
        return _missingConfig();
      } on FormatException {
        // Loads do not take the lock: a save may have moved the file aside since
        // it was read, and that newer report must stay.
        if (unreadableConfig.value == before) {
          unreadableConfig.value = (path: file.path, movedAside: false);
        }
        return {};
      }
      // Any other error is thrown: taken for an empty config, the save that
      // follows would wipe the file.
    }
  }

  static Map<String, dynamic> _missingConfig() {
    if (_knownContent != null) _sawOtherContent = true;
    return _readable({});
  }

  /// The config is fine again, for example after a manual fix. A copy that was
  /// moved aside still holds the old data, so that report stays or comes back.
  static Map<String, dynamic> _readable(Map<String, dynamic> config) {
    if (isConfigUnreadable) {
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
    final content = const JsonEncoder.withIndent('  ').convert(config);
    try {
      await createPrivateFile(temp.path);
      await temp.writeAsString(content, flush: true);
      await _keepUnreadable(File(target));
      await _retryOnWindows(() => temp.rename(target));
      _knownContent = utf8.encode(content);
      lastSaveError.value = null;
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

  /// Writes a new file that holds a password, readable by the owner only.
  static Future<void> writePrivateFile(String path, String content) async {
    await createPrivateFile(path);
    await File(path).writeAsString(content);
  }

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
        await _restrictToOwner(file);
        final config = await _readConfig();
        if (_hasOldToken(config)) await _writeConfig(config);
      }, report: false);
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

  /// Changes only the keys in [changes] of one entry, on the entry as it is in
  /// the file: the copy a window holds may be older than what another window
  /// saved. Keys the app does not know are kept.
  ///
  /// [key] is the entry's `id` in `profiles`, its `path` in the other sections,
  /// and may itself be in [changes].
  static Future<PatchResult> patchEntry(
          String section, String key, Map<String, dynamic> changes) =>
      _synchronized(() async {
        final config = await _readConfig();
        final keyField = section == 'profiles' ? 'id' : 'path';
        final entries = (config[section] as List<dynamic>?)
                ?.cast<Map<String, dynamic>>() ??
            [];
        final entry =
            entries.where((e) => _hasKey(e, key, keyField)).firstOrNull;
        if (entry == null) return PatchResult.missing;
        final newKey = changes[keyField] ?? key;
        if (newKey != key &&
            entries.any((e) => _keyOf(e, keyField) == newKey)) {
          return PatchResult.conflict;
        }
        if (changes.isNotEmpty) {
          entry.addAll(changes);
          await _writeConfig(config);
        }
        return PatchResult.patched;
      });

  /// Adds [entry], or returns [PatchResult.conflict] when one with its `path` is
  /// already there: replacing that one would drop its nginx and database links.
  static Future<PatchResult> addEntry(
          String section, Map<String, dynamic> entry) =>
      _synchronized(() async {
        final config = await _readConfig();
        final entries = (config[section] as List<dynamic>?)
                ?.cast<Map<String, dynamic>>() ??
            [];
        if (entries.any((e) => _keyOf(e) == entry['path'])) {
          return PatchResult.conflict;
        }
        config[section] = [...entries, entry];
        await _writeConfig(config);
        return PatchResult.patched;
      });

  /// The key of [entry] as the models read it: as text, whatever its type.
  static String _keyOf(Map<String, dynamic> entry, [String field = 'path']) =>
      (entry[field] ?? '').toString();

  /// Whether a change of [key] is about [entry]. Never for an empty key: all
  /// entries that lack one would count as the same.
  static bool _hasKey(Map<String, dynamic> entry, String key,
          [String field = 'path']) =>
      key.isNotEmpty && _keyOf(entry, field) == key;

  /// The keys whose value differs between two versions of an entry, for
  /// [patchEntry].
  static Map<String, dynamic> changedKeys(
          Map<String, dynamic> old, Map<String, dynamic> updated) =>
      {
        for (final MapEntry(:key, :value) in updated.entries)
          if (value != old[key]) key: value,
      };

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
      venvs.removeWhere((v) => _hasKey(v, path));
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
      profiles.removeWhere((p) => _hasKey(p, id, 'id'));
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
      projects.removeWhere((p) => _hasKey(p, path));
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

  static Future<void> removeWorkspace(String path) =>
    _synchronized(() async {
      final config = await _readConfig();
      final workspaces = (config['workspaces'] as List<dynamic>?)
              ?.cast<Map<String, dynamic>>() ??
          [];
      workspaces.removeWhere((w) => _hasKey(w, path));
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
    final saved = settings['gitAccounts'];
    final accounts = saved is List ? saved.whereType<Map>().toList() : <Map>[];
    if (accounts.isEmpty) return null;
    final defaultName = (settings['defaultGitAccount'] ?? '').toString();
    final account = defaultName.isNotEmpty
        ? accounts
            .where((a) => (a['name'] ?? '').toString() == defaultName)
            .firstOrNull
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

  /// The names saved under [key] of [settings]; empty when it is not a list.
  static List<String> namesIn(Map<String, dynamic> settings, String key) {
    final saved = settings[key];
    return saved is List ? saved.map((e) => e.toString()).toList() : [];
  }

  /// For use inside [updateSettings]: adds and removes only these names, so that
  /// names this window does not show or know are kept.
  static void changeNames(Map<String, dynamic> settings, String key,
      {Iterable<String> add = const [], Iterable<String> remove = const []}) {
    settings[key] = ({...namesIn(settings, key), ...add}
          ..removeAll(remove))
        .toList();
  }

  /// Check if a port is already used by another project
  static Future<String?> checkPortConflict(
      int httpPort, int longpollingPort, String? excludePath) async {
    final projects = await loadProjects();
    for (final p in projects) {
      if (excludePath != null && _keyOf(p) == excludePath) continue;
      final name = p['name'] ?? '';
      final usedHttp = intOf(p['httpPort']);
      final usedLongpolling = intOf(p['longpollingPort']);
      if (usedHttp == httpPort) {
        return 'HTTP port $httpPort is already used by project "$name"';
      }
      if (usedLongpolling == longpollingPort) {
        return 'Longpolling port $longpollingPort is already used by project "$name"';
      }
      if (usedHttp == longpollingPort) {
        return 'Longpolling port $longpollingPort conflicts with HTTP port of project "$name"';
      }
      if (usedLongpolling == httpPort) {
        return 'HTTP port $httpPort conflicts with longpolling port of project "$name"';
      }
    }
    return null;
  }
}
