// Một `gh` giả cho code gọi `gh` thật. App tìm `gh` qua PATH, thứ chỉ đặt được cho một
// tiến trình mới, nên những test đó nằm trong một file ở `support/` và chạy bằng
// `flutter test` riêng, qua [runWithFakeGh].

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/services/platform_service.dart';
import 'package:path/path.dart' as p;

import 'folders.dart';

/// Chạy `support/[file]`, nơi có đúng [rows] test, hoặc chỉ [group] của nó. [script] là phần trả lời của `gh`;
/// `$root` trong đó là thư mục tạm [fakeGhRoot]. Một test thay nó bằng [ghAnswers].
/// Trả về thư mục đó, còn tới hết test.
Future<String> runWithFakeGh(String file,
    {required int rows,
    required String script,
    String? group,
    Map<String, String> environment = const {}}) async {
  final temp = Directory.systemTemp.createTempSync('fake_gh_');
  addTearDown(() => temp.deleteSync(recursive: true));
  final root = temp.resolveSymbolicLinksSync();
  Directory(p.join(root, 'home')).createSync();
  writeScript(p.join(root, 'bin', 'gh'), '''
root='$root'
echo "\$*" >> "\$root/gh.log"
[ ! -e "\$root/answers.sh" ] || { . "\$root/answers.sh"; exit; }
$script''');
  final flutter = await Process.start(
    p.join(Platform.environment['FLUTTER_ROOT']!, 'bin', 'flutter'),
    [
      '--suppress-analytics',
      'test',
      '--no-pub',
      '--reporter',
      'expanded',
      if (group != null) ...['--name', '^$group '],
      p.join('test', 'support', file),
    ],
    environment: {
      ...environment,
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
  expect(output, contains(endsWith('+$rows: All tests passed!')));
  return root;
}

/// App tìm `gh` ở vài chỗ cố định trước, rồi mới tới PATH: ở đây không chỗ nào có.
base class _OnlyPath extends IOOverrides {
  @override
  File createFile(String path) => super.createFile(
      p.basename(path) == 'gh' ? '/no-such-folder/gh' : path);
}

/// Thư mục tạm của [runWithFakeGh], rỗng khi file được mở cách khác.
final fakeGhRoot = Platform.environment['OAC_GH_ROOT'] ?? '';

final _log = File(p.join(fakeGhRoot, 'gh.log'));

/// Các lệnh `gh pr …` của test này.
List<String> ghPrCalls() => _log.existsSync()
    ? [
        for (final line in _log.readAsLinesSync())
          if (line.startsWith('pr ')) line,
      ]
    : [];

final _answers = File(p.join(fakeGhRoot, 'answers.sh'));

/// Từ giờ tới hết test, `gh` trả lời bằng [script].
void ghAnswers(String script) => _answers.writeAsStringSync(script);

/// Gọi trong `main`: mỗi test dừng ngay nếu app sẽ gặp `gh` thật hay config thật.
void requireFakeGh() {
  setUp(() async {
    // Config ở đây là file thật trong HOME, nên HOME cũng phải là thư mục tạm.
    if (fakeGhRoot.isEmpty ||
        Platform.environment['HOME'] != p.join(fakeGhRoot, 'home')) {
      throw StateError('Chỉ chạy qua runWithFakeGh');
    }
    IOOverrides.global = _OnlyPath();
    if (await PlatformService.ghPath != 'gh') throw StateError('gh thật');
    final found = Process.runSync('/bin/sh', ['-c', 'command -v gh']);
    if ((found.stdout as String).trim() != p.join(fakeGhRoot, 'bin', 'gh')) {
      throw StateError('gh thật: ${found.stdout}');
    }
    for (final file in [_log, _answers]) {
      if (file.existsSync()) file.deleteSync();
    }
  });
  tearDown(() => IOOverrides.global = null);
}
