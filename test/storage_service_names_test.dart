// `StorageService.namesIn` và `changeNames`: danh sách repo đã ghim, đã chọn được
// lưu theo từng tên thêm, bớt. Chỉ sửa map trong bộ nhớ, không đọc hay ghi file.

import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/services/storage_service.dart';

void main() {
  const malformed = <String, Object?>{
    'null': null,
    'a string': 'one',
    'an object': {'one': true},
  };

  test('namesIn returns every entry as text', () {
    expect(
        StorageService.namesIn({
          'names': ['one', 2],
        }, 'names'),
        ['one', '2']);
  });

  malformed.forEach((name, value) {
    test('a saved value that is $name counts as empty and can be replaced', () {
      final settings = <String, dynamic>{'names': value};
      expect(StorageService.namesIn(settings, 'names'), isEmpty);

      StorageService.changeNames(settings, 'names', add: ['new']);

      expect(settings, {
        'names': ['new'],
      });
    });
  });

  group('changeNames', () {
    late Map<String, dynamic> settings;
    setUp(() => settings = {
          'names': ['one', 'hidden', 'two'],
          'others': ['one'],
        });

    void expectNames(List<String> names) => expect(settings, {
          'names': names,
          'others': ['one'],
        });

    test('adds at the end, without duplicates', () {
      StorageService.changeNames(settings, 'names',
          add: ['two', 'three', 'three']);
      expectNames(['one', 'hidden', 'two', 'three']);
    });

    test('removes only the given names', () {
      StorageService.changeNames(settings, 'names',
          remove: ['two', 'one', 'not there']);
      expectNames(['hidden']);
    });

    test('drops duplicates that are already saved', () {
      settings['names'] = ['one', 'one', 'two'];
      StorageService.changeNames(settings, 'names');
      expectNames(['one', 'two']);
    });
  });
}
