// `runGitWithInput` với một script thay cho git: input, môi trường và output phải tới nơi
// nguyên vẹn, và app không bị treo hay lỗi khi git kết thúc sớm. Kèm `followProcess`, thứ
// mọi dialog git dùng để đọc output.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/services/git_process.dart';
import 'package:odoo_auto_config/services/git_service.dart';

import 'support/folders.dart';

/// Thư mục tạm, với [body] là git mà app sẽ chạy.
String _git(String body) {
  final temp = Directory.systemTemp.createTempSync('git_input_');
  addTearDown(() => temp.deleteSync(recursive: true));
  GitService.debugOverrideCachedGitPath(writeScript('${temp.path}/git', body));
  addTearDown(() => GitService.debugOverrideCachedGitPath(null));
  return temp.resolveSymbolicLinksSync();
}

Future<({int exitCode, List<String> lines})> _run(String root,
    {List<String> args = const [],
    String input = '',
    Map<String, String> environment = const {}}) async {
  final lines = <String>[];
  final exitCode = await runGitWithInput(args,
      root: root, input: input, environment: environment, onOutput: lines.add);
  return (exitCode: exitCode, lines: lines);
}

void main() {
  test('the input arrives unchanged, in UTF-8, and then ends', () async {
    final root = _git('cat > input; echo done');
    for (final input in [
      '', 'a\x00b\x00', 'tài liệu 한국어 😀\x00', 'new\nline\r\n\x00 "\'\\\$HOME%PATH%', //
    ]) {
      final result = await _run(root, input: input);
      expect(result.exitCode, 0);
      expect(result.lines, ['done']);
      expect(File('$root/input').readAsBytesSync(), utf8.encode(input));
    }
  });

  test('a large input that git answers while it still reads', () async {
    final root = _git('cat');
    final lines = [for (var i = 0; i < 100000; i++) 'line $i of the input'];
    final result = await _run(root, input: '${lines.join('\n')}\n');
    expect(result.exitCode, 0);
    expect(result.lines, lines);
  });

  test('git that ends without reading a large input: its exit code and output '
      'count', () async {
    final root = _git('echo "why it failed" >&2; exit 3');
    final result = await _run(root, input: 'x' * (4 << 20));
    expect(result.exitCode, 3);
    expect(result.lines, ['why it failed']);
  });

  test('arguments and folder arrive as they are, without a shell', () async {
    final root = _git('pwd; printf "%s|" "\$@"');
    final result = await _run(root,
        args: ['R&D', 'a b', '"q"', r'$HOME', '%PATH%', '*', '', 'x;y']);
    expect(result.lines, [root, r'R&D|a b|"q"|$HOME|%PATH%|*||x;y|']);
  });

  test('the given environment is added to the common one and wins over it',
      () async {
    final root = _git('echo "\$GIT_TERMINAL_PROMPT \$LANGUAGE \$GIT_INDEX_FILE '
        '[\$GIT_LITERAL_PATHSPECS] \${PATH:+path}"');
    expect((await _run(root)).lines.single, matches(r'^0 en \S* ?\[\] path$'));
    final result = await _run(root,
        environment: {'GIT_INDEX_FILE': '/my index', 'LANGUAGE': 'vi'});
    expect(result.lines, ['0 vi /my index [] path']);
  });

  test('both outputs are handed over line by line, also broken text and a last '
      'line without an end', () async {
    final root = _git(r'printf "one\ntwo \377\n\nlast"; printf "err" >&2');
    final result = await _run(root);
    expect(result.lines.where((l) => l != 'err'),
        ['one', 'two \uFFFD', '', 'last']);
    expect(result.lines, contains('err'));
  });

  test('output that comes shortly after the end of git still counts', () async {
    final root = _git('(sleep 0.5; echo late) & exit 0');
    expect((await _run(root)).lines, ['late']);
  });

  test('git that is not there throws', () async {
    final root = _git('');
    File('$root/git').deleteSync();
    await expectLater(_run(root), throwsA(isA<ProcessException>()));
  });

  group('followProcess', () {
    /// Chạy [script], trả về những gì đã được giao lúc có exit code.
    Future<({int exitCode, List<String> lines, Duration took})> follow(
        String script) async {
      final process = await Process.start('/bin/sh', ['-c', script]);
      final lines = <String>[];
      final clock = Stopwatch()..start();
      final exitCode = await followProcess(process, lines.add);
      return (
        exitCode: exitCode,
        lines: List.of(lines),
        took: clock.elapsed,
      );
    }

    test('all lines of both outputs come before the exit code', () async {
      final result = await follow('i=0; while [ \$i -lt 5000 ]; do '
          'echo "out \$i"; echo "err \$i" >&2; i=\$((i+1)); done; '
          r'printf "last \377"; printf "last err" >&2; exit 7');
      expect(result.exitCode, 7);
      expect(result.lines.where((l) => l.startsWith('out ')),
          [for (var i = 0; i < 5000; i++) 'out $i']);
      expect(result.lines.where((l) => l.startsWith('err ')),
          [for (var i = 0; i < 5000; i++) 'err $i']);
      expect(result.lines, containsAll(['last \uFFFD', 'last err']));
      expect(result.lines, hasLength(10002));
    });

    for (final stream in ['1', '2']) {
      test('waits for output $stream after the end, but not for long', () async {
        final late = await follow('(sleep 1; echo late >&$stream) & exit 3');
        expect(late.lines, ['late']);
        expect(late.exitCode, 3);

        // Như một chương trình mà hook để chạy tiếp.
        final open = await follow(
            'echo done >&$stream; sleep 8 >&$stream & exit 4');
        expect(open.lines, ['done']);
        expect(open.exitCode, 4);
        expect(open.took, greaterThan(const Duration(milliseconds: 1500)));
        expect(open.took, lessThan(const Duration(seconds: 5)));
      });
    }
  });
}
