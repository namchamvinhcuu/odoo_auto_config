// Regression test: file config chứa GitHub token và mật khẩu database dạng chữ
// thường. Nó phải chỉ chủ sở hữu đọc được (600) trước khi nội dung được ghi, và
// không còn giữ bản sao token cũ ở `settings.gitToken`.
//
// ── An toàn ──
// `RedirectConfigIO` chuyển mọi file trong thư mục config thật sang thư mục tạm, và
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

import 'support/redirect_config_io.dart';

const _tokenA = 'fake-token-aaa';
const _tokenB = 'fake-token-bbb';
const _oldToken = 'fake-token-old-copy';
const _dbPassword = 'fake-db-password'; // secret-allow: chuỗi giả

/// `build()` thật quét Python/Docker/Postgres của máy, nên phải bỏ.
class _NoScanSettingsNotifier extends SettingsNotifier {
  @override
  SettingsState build() => const SettingsState();
}

class _StopBeforeWrite implements Exception {}

void main() {
  late Directory temp;
  late File config;
  late RedirectConfigIO io;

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
    config = File(p.join(temp.path, configFileName));
    io = RedirectConfigIO(temp.path)..checkRedirected();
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
        io.wrapWrites = (real) => ObservedFile(real,
            onWrite: (file, _) async => modesAtWrite.add(await modeOf(file)));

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

    /// Không có `gitToken` thì bước lúc khởi động chỉ đổi quyền, không ghi lại.
    Map<String, dynamic> cleanConfig() {
      final json = legacyConfig();
      (json['settings'] as Map).remove('gitToken');
      return json;
    }

    Future<void> expectNextSaveRestricts() async {
      expect(await saved(), cleanConfig());
      io.wrapConfig = null;
      await isolated(() => StorageService.addProject({'path': '/p/one'}));
      expect(await modeOf(config), '600');
    }

    test('startup chmod fails: logged without secrets, next save fixes it',
        () async {
      await writeExisting(cleanConfig());
      // chmod thật chạy trên một path tạm không tồn tại nên trả mã lỗi.
      final missing = p.join(temp.path, 'missing', configFileName);
      io.wrapConfig = (real) => ObservedFile(real, reportedPath: missing);

      await isolated(StorageService.secureExistingConfig);

      expectOneCleanLog('chmod 600 $missing failed');
      await expectNextSaveRestricts();
    });

    test('startup stat throws: logged without secrets, next save fixes it',
        () async {
      await writeExisting(cleanConfig());
      io.wrapConfig = (real) => ObservedFile(real,
          statError: const FileSystemException('stat refused'));

      await isolated(StorageService.secureExistingConfig);

      expectOneCleanLog('stat refused');
      await expectNextSaveRestricts();
    });

    test('a save that cannot create a private file fails and writes nothing',
        () async {
      await writeExisting(legacyConfig(), mode: '600');
      final before = await config.readAsBytes();
      // Thư mục chỉ đọc: `.tmp` cũ không xóa được, nhưng vẫn ghi vào được, nên
      // nếu lần lưu bỏ qua lỗi thì token nằm lại trong một file 644.
      final stale = File(p.join(temp.path, tempFileName));
      await stale.writeAsString('stale');
      await File(p.join(temp.path, lockFileName)).create();
      Future<void> chmodDir(String mode) async => expect(
          (await Process.run('chmod', [mode, temp.path])).exitCode, 0);
      await chmodDir('500');

      Object? error;
      try {
        await isolated(() => StorageService.addProject({'path': '/p/one'}));
      } catch (e) {
        error = e;
      } finally {
        await chmodDir('700');
      }

      expect(error, isA<FileSystemException>());
      expectNoSecret(['$error', ...logs]);
      expect(await stale.readAsString(), 'stale');
      expect(await config.readAsBytes(), before);
      expect(await modeOf(config), '600');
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
      io.wrapWrites =
          (real) => ObservedFile(real, onWrite: (_, _) async => writes++);
    });

    test('without a config file it creates nothing', () async {
      final absent = p.join(temp.path, 'absent');
      io = RedirectConfigIO(absent, root: temp.path);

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

      test('a 600 file with gitToken still loses that key', () async {
        await writeExisting(legacyConfig(), mode: '600');

        await isolated(StorageService.secureExistingConfig);

        expect(await config.readAsString(), isNot(contains(_oldToken)));
        expect(await modeOf(config), '600');
      });

      test('a clean 600 file gets no write and no chmod', () async {
        await writeExisting({'settings': {}, 'unknownKey': 42}, mode: '600');
        final before = await config.readAsBytes();
        // chmod trên path không tồn tại sẽ lỗi và để lại log.
        io.wrapConfig = (real) => ObservedFile(real,
            onWrite: (_, _) async => writes++,
            reportedPath: p.join(temp.path, 'missing', configFileName));

        await isolated(StorageService.secureExistingConfig);

        expect(logs, isEmpty);
        expect(writes, 0);
        expect(await config.readAsBytes(), before);
        // Không lấy khóa: file khóa không hề được tạo.
        expect(await File(p.join(temp.path, lockFileName)).exists(), isFalse);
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
      io.wrapWrites = (real) => ObservedFile(real, onWrite: (_, _) async {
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
