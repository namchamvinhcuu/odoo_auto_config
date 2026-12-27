// Hai dialog tạo pull request không push gì khi repo đang ở nhánh khác với nhánh trên màn
// hình. Các test nằm trong `support/pr_dialogs_main.dart` và chạy bằng `flutter test`
// riêng: app tìm `gh` qua PATH, thứ chỉ đặt được cho một tiến trình mới.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'support/folders.dart';

void main() {
  test('CreatePRDialog and RepoCreatePRDialog with a fake gh', () async {
    final temp = Directory.systemTemp.createTempSync('pr_dialogs_');
    addTearDown(() => temp.deleteSync(recursive: true));
    final root = temp.resolveSymbolicLinksSync();
    Directory(p.join(root, 'home')).createSync();
    writeScript(p.join(root, 'bin', 'gh'), '''
echo "\$*" >> '$root/gh.log'
[ "\$1" != pr ] || echo https://example.invalid/pull/1''');
    final flutter = await Process.start(
      p.join(Platform.environment['FLUTTER_ROOT']!, 'bin', 'flutter'),
      [
        '--suppress-analytics',
        'test',
        '--no-pub',
        '--reporter',
        'expanded',
        p.join('test', 'support', 'pr_dialogs_main.dart'),
      ],
      environment: {
        'HOME': p.join(root, 'home'),
        'OAC_GH_ROOT': root,
        'PATH': '${p.join(root, 'bin')}:${Platform.environment['PATH']}',
      },
    );
    addTearDown(flutter.kill);
    final output = <String>[];
    final read = [
      for (final stream in [flutter.stdout, flutter.stderr])
        stream
            .transform(utf8.decoder)
            .transform(const LineSplitter())
            .forEach(output.add),
    ];
    final code = await flutter.exitCode.timeout(const Duration(seconds: 150),
        onTimeout: () => fail(output.join('\n')));
    await Future.wait(read);
    expect(code, 0, reason: output.join('\n'));
    expect(output, contains(endsWith('+10: All tests passed!')));
  }, skip: Platform.isWindows, timeout: const Timeout(Duration(minutes: 3)));
}
