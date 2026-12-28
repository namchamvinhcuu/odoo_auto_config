// Regression test cho bug: lần lưu lỗi không báo cho người dùng, vì đa số nơi gọi
// không chờ kết quả. `StorageService.lastSaveError` nay giữ lỗi đó cho banner.
//
// Chạy trên file thật trong thư mục tạm, xem `support/redirect_config_io.dart`.

@Timeout(Duration(seconds: 20))
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/providers/save_error_provider.dart';
import 'package:odoo_auto_config/services/storage_service.dart';
import 'package:path/path.dart' as p;

import 'support/redirect_config_io.dart';

class _CallbackError implements Exception {}

/// File khóa mở không được.
class _LockedOut extends ObservedFile {
  _LockedOut(super.real, this.error);

  final Object error;

  @override
  Future<RandomAccessFile> open({FileMode mode = FileMode.read}) async =>
      throw error;
}

void main() {
  const error = FileSystemException('no space left');
  final source = StorageService.lastSaveError;

  late Directory temp;
  late File config;
  late RedirectConfigIO io;

  Future<T> isolated<T>(Future<T> Function() body) =>
      IOOverrides.runWithIOOverrides(body, io);

  Future<void> save() =>
      isolated(() => StorageService.addProject({'path': '/p/one'}));

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('oac_save_error_');
    addTearDown(() => temp.delete(recursive: true));
    config = File(p.join(temp.path, configFileName));
    io = RedirectConfigIO(temp.path)..checkRedirected();
    source.value = null;
    addTearDown(() => source.value = null);
  });

  for (final (name, breakSaves) in <(String, void Function())>[
    (
      'write',
      () => io.wrapTemp =
          (real) => ObservedFile(real, onWrite: (_, _) async => throw error),
    ),
    (
      'private-file creation',
      () => StorageService.createPrivateFile = (_) async => throw error,
    ),
    ('lock', () => io.wrapLock = (real) => _LockedOut(real, error)),
  ]) {
    test('a failed $name is reported and rethrown; the next save clears it',
        () async {
      final createPrivateFile = StorageService.createPrivateFile;
      breakSaves();

      await expectLater(save(), throwsA(same(error)));
      expect(source.value, same(error));

      io.wrapTemp = io.wrapLock = null;
      StorageService.createPrivateFile = createPrivateFile;
      await save();
      expect(source.value, isNull);
    });
  }

  test('an error thrown by the caller of updateSettings is not reported',
      () async {
    await expectLater(
        isolated(
            () => StorageService.updateSettings((_) => throw _CallbackError())),
        throwsA(isA<_CallbackError>()));

    expect(source.value, isNull);
  });

  test('a failure of the startup step is not reported', () async {
    const content = '{"settings": {"gitToken": "fake-token"}}';
    await config.writeAsString(content);
    var refused = 0;
    io.wrapTemp = (real) => ObservedFile(real, onWrite: (_, _) async {
          refused++;
          throw error;
        });

    await isolated(StorageService.secureExistingConfig);

    expect(refused, 1);
    expect(await config.readAsString(), content);
    expect(source.value, isNull);
  });

  test('a patch that writes nothing keeps the report', () async {
    await config.writeAsString(jsonEncode({
      'projects': [
        {'path': '/p/one'},
        {'path': '/p/two'},
      ],
    }));
    source.value = error;

    for (final (key, result) in [
      ('/p/gone', PatchResult.missing),
      ('/p/one', PatchResult.conflict),
    ]) {
      expect(
          await isolated(() =>
              StorageService.patchEntry('projects', key, {'path': '/p/two'})),
          result);
      expect(source.value, same(error));
    }
  });

  test('the provider shows an earlier error and stops listening when disposed',
      () {
    // ignore: invalid_use_of_protected_member
    bool isListenedTo() => source.hasListeners;
    source.value = error;
    final container = ProviderContainer();

    expect(container.read(saveErrorProvider), same(error));
    expect(isListenedTo(), isTrue);

    container.dispose();
    expect(isListenedTo(), isFalse);
  });
}
