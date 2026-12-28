// `StorageService.patchEntry`: chỉ đổi các khóa được đưa vào, trên mục đang có
// trong file. Bản trong bộ nhớ của một cửa sổ có thể cũ hơn những gì cửa sổ khác
// đã lưu, nên ghi lại cả mục là mất dữ liệu.
//
// Chạy trên file thật trong thư mục tạm, xem `support/redirect_config_io.dart`.

@Timeout(Duration(seconds: 20))
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/services/storage_service.dart';
import 'package:path/path.dart' as p;

import 'support/redirect_config_io.dart';

void main() {
  late File config;
  late RedirectConfigIO io;

  Future<PatchResult> patch(
          String section, String key, Map<String, dynamic> changes) =>
      IOOverrides.runWithIOOverrides(
          () => StorageService.patchEntry(section, key, changes), io);

  Future<Object?> saved() async => jsonDecode(await config.readAsString());

  setUp(() async {
    final temp = await Directory.systemTemp.createTemp('oac_patch_entry_');
    addTearDown(() => temp.delete(recursive: true));
    config = File(p.join(temp.path, configFileName));
    io = RedirectConfigIO(temp.path)..checkRedirected();
  });

  for (final (section, keyField, otherField) in [
    ('registered_venvs', 'path', 'id'),
    ('projects', 'path', 'id'),
    ('workspaces', 'path', 'id'),
    ('profiles', 'id', 'path'),
  ]) {
    group('$section, keyed by $keyField:', () {
      // `otherField` mang giá trị khóa của mục khác, để lộ việc tìm nhầm trường.
      Map<String, dynamic> first() =>
          {keyField: 'k1', otherField: 'k2', 'name': 'one'};
      Map<String, dynamic> second() => {
            keyField: 'k2',
            otherField: 'k1',
            'name': 'two',
            'db': 'old',
            'unknown': {'a': 1},
          };
      Map<String, dynamic> third() => {keyField: 'k3', 'name': 'three'};

      Map<String, dynamic> configWith(Map<String, dynamic> middle) => {
            'settings': {'theme': 'dark'},
            section: [first(), middle, third()],
            'unknownSection': [1],
          };

      /// Khác định dạng app ghi ra, để lộ mọi lần ghi lại.
      late String before;

      setUp(() async {
        before = '${jsonEncode(configWith(second()))}\n';
        await config.writeAsString(before);
      });

      test('changes and adds only the given keys, in place', () async {
        expect(await patch(section, 'k2', {'name': 'new', 'favourite': true}),
            PatchResult.patched);

        expect(await saved(),
            configWith({...second(), 'name': 'new', 'favourite': true}));
      });

      test('writes an explicit null as null', () async {
        expect(await patch(section, 'k2', {'db': null}), PatchResult.patched);

        // `equals` coi khóa thiếu khác với khóa bằng null.
        expect(await saved(), configWith({...second(), 'db': null}));
      });

      test('can change the key itself', () async {
        expect(await patch(section, 'k2', {keyField: 'k9', 'name': 'moved'}),
            PatchResult.patched);

        expect(await saved(),
            configWith({...second(), keyField: 'k9', 'name': 'moved'}));
      });

      test('accepts its own key among the changes', () async {
        expect(await patch(section, 'k2', {keyField: 'k2', 'name': 'new'}),
            PatchResult.patched);

        expect(await saved(), configWith({...second(), 'name': 'new'}));
      });

      test('refuses the key of another entry and writes nothing', () async {
        expect(await patch(section, 'k2', {keyField: 'k3', 'name': 'new'}),
            PatchResult.conflict);

        expect(await config.readAsString(), before);
      });

      test('reports an entry that is gone and writes nothing', () async {
        expect(await patch(section, 'gone', {'name': 'new'}),
            PatchResult.missing);

        expect(await config.readAsString(), before);
      });
    });
  }

  test('a config without the section: missing, nothing is written', () async {
    await config.writeAsString('{}');

    expect(await patch('projects', 'k1', {'name': 'new'}), PatchResult.missing);

    expect(await config.readAsString(), '{}');
  });

  test('patches made at the same time are all kept', () async {
    await config.writeAsString(jsonEncode({
      'projects': [
        {'path': '/p/one'},
      ],
    }));

    await Future.wait([
      patch('projects', '/p/one', {'a': 1}),
      patch('projects', '/p/one', {'b': 2}),
    ]);

    expect(await saved(), {
      'projects': [
        {'path': '/p/one', 'a': 1, 'b': 2},
      ],
    });
  });
}
