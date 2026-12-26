// Regression test: file config chứa GitHub token và mật khẩu database dạng chữ
// thường. Nó phải chỉ chủ sở hữu đọc được (600) trước khi nội dung được ghi, và
// không còn giữ bản sao token cũ ở `settings.gitToken`.
//
// ── An toàn ──
// `_RedirectIO` chuyển mọi file trong thư mục config thật sang thư mục tạm, và
// `File` trả về báo path tạm, nên `chmod` thật chỉ chạm file tạm. Path nào khác
// thì ném lỗi trước khi chạm đĩa. Mọi token ở đây đều là chuỗi giả.

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/providers/settings_provider.dart';
import 'package:odoo_auto_config/services/storage_service.dart';
import 'package:path/path.dart' as p;

const _configName = 'odoo_auto_config.json';
const _tokenA = 'fake-token-aaa';
const _tokenB = 'fake-token-bbb';
const _oldToken = 'fake-token-old-copy';
const _dbPassword = 'fake-db-password'; // secret-allow: chuỗi giả

final _liveDir = p.join(
  Platform.environment['HOME'] ?? Platform.environment['USERPROFILE'] ?? '.',
  '.config',
  'odoo_auto_config',
);

base class _RedirectIO extends IOOverrides {
  _RedirectIO(this.tempDir, {String? root}) : root = root ?? tempDir;

  final String tempDir;

  /// Path nằm ngoài thư mục này bị chặn.
  final String root;

  /// Bọc file config, để quan sát lúc ghi hoặc giả lỗi.
  File Function(File real)? wrapConfig;

  String _map(String path) {
    if (path == _liveDir) return tempDir;
    if (p.dirname(path) == _liveDir) return p.join(tempDir, p.basename(path));
    if (path == root || p.isWithin(root, path)) return path;
    throw StateError('Path bị chặn trong test: $path');
  }

  @override
  File createFile(String path) {
    final real = super.createFile(_map(path));
    final wrap = wrapConfig;
    return wrap != null && p.basename(path) == _configName ? wrap(real) : real;
  }

  @override
  Directory createDirectory(String path) => super.createDirectory(_map(path));

  @override
  Future<FileStat> stat(String path) => super.stat(_map(path));
}

/// File thật, thêm chỗ quan sát lúc ghi và chỗ giả lỗi.
class _ObservedFile extends Fake implements File {
  _ObservedFile(this._real, {this.onWrite, this.statError, String? reportedPath})
      : path = reportedPath ?? _real.path;

  final File _real;
  final Future<void> Function(File real)? onWrite;
  final Object? statError;

  /// `chmod` nhận path này.
  @override
  final String path;

  @override
  Directory get parent => _real.parent;

  @override
  Future<bool> exists() => _real.exists();

  @override
  Future<File> create({bool recursive = false, bool exclusive = false}) =>
      _real.create(recursive: recursive, exclusive: exclusive);

  @override
  Future<FileStat> stat() async {
    if (statError case final error?) throw error;
    return _real.stat();
  }

  @override
  Future<String> readAsString({Encoding encoding = utf8}) =>
      _real.readAsString(encoding: encoding);

  @override
  Future<File> writeAsString(String contents,
      {FileMode mode = FileMode.write,
      Encoding encoding = utf8,
      bool flush = false}) async {
    await onWrite?.call(_real);
    return _real.writeAsString(contents,
        mode: mode, encoding: encoding, flush: flush);
  }
}

/// `build()` thật quét Python/Docker/Postgres của máy, nên phải bỏ.
class _NoScanSettingsNotifier extends SettingsNotifier {
  @override
  SettingsState build() => const SettingsState();
}

class _StopBeforeWrite implements Exception {}

void main() {
  late Directory temp;
  late File config;
  late _RedirectIO io;

  Future<T> isolated<T>(Future<T> Function() body) =>
      IOOverrides.runWithIOOverrides(body, io);

  /// 9 bit quyền, dạng bát phân.
  Future<String> modeOf(File file) async =>
      ((await file.stat()).mode & 0x1FF).toRadixString(8);

  Future<void> writeExisting(Object? json, {String mode = '644'}) async {
    await config.writeAsString(jsonEncode(json));
    final result = await Process.run('chmod', [mode, config.path]);
    expect(result.exitCode, 0);
    expect(await modeOf(config), mode);
  }

  Future<Map<String, dynamic>> saved() async =>
      jsonDecode(await config.readAsString()) as Map<String, dynamic>;

  Map<String, dynamic> legacyConfig() => {
        'settings': {
          'gitToken': _oldToken,
          'gitAccounts': [
            {'name': 'a', 'token': _tokenA},
            {'name': 'b', 'token': _tokenB},
          ],
          'defaultGitAccount': 'b',
          'theme': 'dark',
        },
        'profiles': [
          {'id': 'p1', 'dbPassword': _dbPassword},
        ],
      };

  List<String> captureLogs() {
    final logs = <String>[];
    final original = debugPrint;
    debugPrint = (message, {wrapWidth}) => logs.add(message ?? '');
    addTearDown(() => debugPrint = original);
    return logs;
  }

  void expectNoSecret(List<String> logs) {
    for (final secret in [_tokenA, _tokenB, _oldToken, _dbPassword]) {
      expect(logs.join('\n'), isNot(contains(secret)));
    }
  }

  setUp(() async {
    temp =await Directory.systemTemp.createTemp('oac_config_security_');
    addTearDown(() => temp.delete(recursive: true));
    config = File(p.join(temp.path, _configName));
    io = _RedirectIO(temp.path);

    final redirected = await isolated(
        () async => File(p.join(_liveDir, _configName)).path);
    if (redirected != config.path) {
      throw StateError('Config không được chuyển sang thư mục tạm, dừng test.');
    }
  });

  // Windows không có quyền POSIX, và code cũng bỏ qua ở đó.
  final posixGroup = Platform.isWindows ? (_, _) {} : group;

  posixGroup('file mode', () {
    test('a new config file is created with mode 600', () async {
      expect(await config.exists(), isFalse);

      await isolated(() => StorageService.addProject({'path': '/p/one'}));

      expect(await modeOf(config), '600');
      expect(await saved(), {
        'projects': [
          {'path': '/p/one'},
        ],
      });
    });

    test('an existing 644 file becomes 600 and keeps unrelated keys', () async {
      await writeExisting({
        'profiles': [
          {'id': 'p1', 'dbPassword': _dbPassword},
        ],
        'unknownKey': 42,
      });

      await isolated(() => StorageService.addProject({'path': '/p/one'}));

      expect(await modeOf(config), '600');
      expect(await saved(), {
        'profiles': [
          {'id': 'p1', 'dbPassword': _dbPassword},
        ],
        'unknownKey': 42,
        'projects': [
          {'path': '/p/one'},
        ],
      });
    });

    test('a file only its group can read is restricted too', () async {
      await writeExisting({}, mode: '640');

      await isolated(() => StorageService.addProject({'path': '/p/one'}));

      expect(await modeOf(config), '600');
    });

    test('a file that is already 600 stays 600 and still saves', () async {
      await writeExisting({'unknownKey': 42}, mode: '600');

      await isolated(() => StorageService.addProject({'path': '/p/one'}));

      expect(await modeOf(config), '600');
      expect((await saved()).keys, unorderedEquals(['unknownKey', 'projects']));
    });

    for (final existing in [false, true]) {
      test(
          'the ${existing ? 'existing 644' : 'new'} file is 600 before '
          'content is written', () async {
        if (existing) await writeExisting({'unknownKey': 42});
        final modesAtWrite = <String>[];
        io.wrapConfig = (real) => _ObservedFile(real,
            onWrite: (file) async => modesAtWrite.add(await modeOf(file)));

        await isolated(() => StorageService.addProject({'path': '/p/one'}));

        expect(modesAtWrite, ['600']);
        expect((await saved())['projects'], hasLength(1));
      });
    }
  });

  posixGroup('failure to restrict', () {
    late List<String> logs;
    setUp(() => logs = captureLogs());

    void expectOneCleanLog(String expected) {
      expect(logs, [contains(expected)]);
      expectNoSecret(logs);
    }

    Future<void> saveAndExpectSaved() async {
      await isolated(() => StorageService.addProject({'path': '/p/one'}));
      final json = await saved();
      expect(json['projects'], [
        {'path': '/p/one'},
      ]);
      expect(json['profiles'], legacyConfig()['profiles']);
    }

    test('chmod fails: logged without secrets, save completes', () async {
      await writeExisting(legacyConfig());
      // chmod thật chạy trên một path tạm không tồn tại nên trả mã lỗi.
      final missing = p.join(temp.path, 'missing', _configName);
      io.wrapConfig = (real) => _ObservedFile(real, reportedPath: missing);

      await saveAndExpectSaved();

      expectOneCleanLog('chmod 600 $missing failed');
    });

    test('stat throws: logged without secrets, save completes', () async {
      await writeExisting(legacyConfig());
      io.wrapConfig = (real) => _ObservedFile(real,
          statError: const FileSystemException('stat refused'));

      await saveAndExpectSaved();

      expectOneCleanLog('stat refused');
    });
  });

  group('old settings.gitToken copy', () {
    final saves = <String, Future<void> Function()>{
      'updateSettings': () =>
          StorageService.updateSettings((s) => s['theme'] = 'dark'),
      'addProject': () => StorageService.addProject({'path': '/p/one'}),
      'addRegisteredVenv': () =>
          StorageService.addRegisteredVenv({'path': '/v/one'}),
    };

    saves.forEach((name, save) {
      test('$name removes it and keeps the git accounts', () async {
        await config.writeAsString(jsonEncode(legacyConfig()));

        await isolated(save);

        expect(await config.readAsString(), isNot(contains(_oldToken)));
        final expected = legacyConfig()['settings'] as Map<String, dynamic>
          ..remove('gitToken');
        expect((await saved())['settings'], expected);
      });
    });

    test('a config without settings still saves', () async {
      await config.writeAsString(jsonEncode({'unknownKey': 42}));

      await isolated(() => StorageService.addProject({'path': '/p/one'}));

      expect(await saved(), {
        'unknownKey': 42,
        'projects': [
          {'path': '/p/one'},
        ],
      });
    });
  });

  group('secureExistingConfig', () {
    late List<String> logs;
    late int writes;

    setUp(() {
      logs = captureLogs();
      writes = 0;
      io.wrapConfig =
          (real) => _ObservedFile(real, onWrite: (_) async => writes++);
    });

    test('without a config file it creates nothing', () async {
      final absent = p.join(temp.path, 'absent');
      io = _RedirectIO(absent, root: temp.path);

      await isolated(StorageService.secureExistingConfig);

      expect(await Directory(absent).exists(), isFalse);
      expect(logs, isEmpty);
    });

    posixGroup('file mode', () {
      test('a 644 file without gitToken becomes 600, content not written',
          () async {
        final json = legacyConfig();
        (json['settings'] as Map).remove('gitToken');
        await writeExisting(json);
        final before = await config.readAsBytes();

        await isolated(StorageService.secureExistingConfig);

        expect(await modeOf(config), '600');
        expect(await config.readAsBytes(), before);
        expect(writes, 0);
        expect(logs, isEmpty);
      });

      test('a 644 file with gitToken becomes 600 and loses only that key',
          () async {
        await writeExisting(legacyConfig());

        await isolated(StorageService.secureExistingConfig);

        final expected = legacyConfig();
        (expected['settings'] as Map).remove('gitToken');
        expect(await modeOf(config), '600');
        expect(await saved(), expected);
        expect(logs, isEmpty);
      });

      test('a clean 600 file gets no write and no chmod', () async {
        await writeExisting({'settings': {}, 'unknownKey': 42}, mode: '600');
        final before = await config.readAsBytes();
        // chmod trên path không tồn tại sẽ lỗi và để lại log.
        io.wrapConfig = (real) => _ObservedFile(real,
            onWrite: (_) async => writes++,
            reportedPath: p.join(temp.path, 'missing', _configName));

        await isolated(StorageService.secureExistingConfig);

        expect(logs, isEmpty);
        expect(writes, 0);
        expect(await config.readAsBytes(), before);
      });
    });

    const brokenJson =
        '{"settings": {"gitToken": "$_oldToken" "p": "$_dbPassword"';

    test('the broken JSON fixture has an error message that quotes the token',
        () {
      expect(
        () => jsonDecode(brokenJson),
        throwsA(isA<FormatException>()
            .having((e) => '$e', 'text', contains(_oldToken))),
      );
    });

    final unusable = <String, List<int>>{
      'broken JSON': utf8.encode(brokenJson),
      'an empty file': [],
      'settings as a list': utf8.encode(
          '{"settings": [{"gitToken": "$_oldToken"}], "p": "$_dbPassword"}'),
      'a top-level list': utf8.encode('[{"gitToken": "$_oldToken"}]'),
      'invalid UTF-8': [...utf8.encode('{"gitToken": "$_oldToken'), 0xFF],
    };

    unusable.forEach((name, bytes) {
      test('$name is left as it is and no secret is logged', () async {
        await config.writeAsBytes(bytes);

        await isolated(StorageService.secureExistingConfig);

        expect(await config.readAsBytes(), bytes);
        expect(writes, 0);
        expectNoSecret(logs);
      });
    });

    test('a save started right after the un-awaited call loses nothing',
        () async {
      await config.writeAsString(jsonEncode(legacyConfig()));

      await isolated(() async {
        final securing = StorageService.secureExistingConfig();
        await StorageService.addProject({'path': '/p/one'});
        await securing;
      });

      final expected = legacyConfig()
        ..['projects'] = [
          {'path': '/p/one'},
        ];
      (expected['settings'] as Map).remove('gitToken');
      expect(await saved(), expected);
    });

    test('a save started during its rewrite waits and loses nothing', () async {
      await config.writeAsString(jsonEncode(legacyConfig()));
      Future<void>? save;
      io.wrapConfig = (real) => _ObservedFile(real, onWrite: (_) async {
            if (save != null) return;
            // Có khóa: save phải chờ nên hết giờ. Không khóa: save xong trước
            // rồi bị nội dung cũ ghi đè.
            await (save = StorageService.addProject({'path': '/p/one'}))
                .timeout(const Duration(milliseconds: 300), onTimeout: () {});
          });

      await isolated(StorageService.secureExistingConfig);
      expect(save, isNotNull);
      await save;

      final expected = legacyConfig()
        ..['projects'] = [
          {'path': '/p/one'},
        ];
      (expected['settings'] as Map).remove('gitToken');
      expect(await saved(), expected);
    });
  });

  group('SettingsNotifier git accounts', () {
    late SettingsNotifier notifier;

    setUp(() {
      final container = ProviderContainer(overrides: [
        settingsProvider.overrideWith(_NoScanSettingsNotifier.new),
      ]);
      addTearDown(container.dispose);
      notifier = container.read(settingsProvider.notifier);
    });

    /// Các hàm sửa account không trả Future. Xếp hàng sau chúng trong khóa của
    /// StorageService, rồi dừng trước khi ghi để không tự làm sạch file.
    Future<void> waitForSave() => expectLater(
          StorageService.updateSettings((_) => throw _StopBeforeWrite()),
          throwsA(isA<_StopBeforeWrite>()),
        );

    Future<void> expectSaved(
        List<Map<String, dynamic>> accounts, String? defaultToken) async {
      final settings = (await saved())['settings'] as Map<String, dynamic>;
      expect(settings.containsKey('gitToken'), isFalse);
      expect(settings['gitAccounts'], accounts);
      expect(await StorageService.getDefaultGitToken(), defaultToken);
    }

    test('add, edit and remove never write gitToken; default token is right',
        () => isolated(() async {
              const a = {'name': 'a', 'token': _tokenA};
              const b = {'name': 'b', 'token': _tokenB};
              const edited = {'name': 'a2', 'token': 'fake-token-edited'};

              notifier.addGitAccount(a);
              await waitForSave();
              await expectSaved([a], _tokenA);

              notifier.addGitAccount(b);
              await waitForSave();
              await expectSaved([a, b], _tokenA);

              notifier.editGitAccount(0, edited);
              await waitForSave();
              await expectSaved([edited, b], 'fake-token-edited');

              notifier.deleteGitAccount(0);
              await waitForSave();
              await expectSaved([b], _tokenB);

              notifier.deleteGitAccount(0);
              await waitForSave();
              await expectSaved([], null);
            }));
  });
}
