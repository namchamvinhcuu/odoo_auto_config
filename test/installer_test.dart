// `runInstaller` with real programs: `sh` scripts in a temporary folder, started by
// their full path.

@TestOn('!windows')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/services/installer.dart';
import 'package:path/path.dart' as p;

import 'support/folders.dart';

void main() {
  late String temp;
  late List<String> lines;

  setUp(() {
    final created = Directory.systemTemp.createTempSync('installer_');
    addTearDown(() => created.deleteSync(recursive: true));
    temp = created.resolveSymbolicLinksSync();
    lines = [];
  });

  Future<int> run(String script, {List<String> args = const []}) => runInstaller((
        executable: writeScript(p.join(temp, 'tool'), script),
        args: args,
        description: 'tool --now',
      ), lines.add, done: 'All there!', failed: 'Removal failed');

  test('shows the command, its output in order, and the result', () async {
    final code = await run(r'echo "one $1"; echo; echo two; echo three',
        args: ['a b']);

    expect(code, 0);
    expect(lines, [
      '[+] Running: tool --now', '', //
      'one a b', 'two', 'three', '', '[+] All there!',
    ]);
  });

  test('marks what comes from stderr', () async {
    expect(await run('echo careful >&2'), 0);
    expect(lines, contains('[WARN] careful'));
    expect(lines.last, '[+] All there!');
  });

  test('a failure gives the exit code and the text for it', () async {
    expect(await run('echo "E: locked" >&2; exit 7'), 7);
    expect(lines, contains('[WARN] E: locked'));
    expect(lines.last, '[ERROR] Removal failed with exit code 7');
    expect(lines, isNot(contains('[+] All there!')));
  });

  // Regression test for D19: the strict decoder threw, and a running install was
  // reported as failed.
  test('output that is not UTF-8 does not stop it', () async {
    final code = await run(r"printf 'caf\351 ok\n'; printf 'x\377\n' >&2; "
        'sleep 0.1; echo end');

    expect(code, 0);
    expect(lines, containsAllInOrder(['caf\uFFFD ok', 'end', '[+] All there!']));
    expect(lines, contains('[WARN] x\uFFFD'));
  });

  test('a spinner is one line', () async {
    await run(r"for c in / - '\' '|'; do echo $c; done; echo end");
    expect(lines.where((line) => line == '...'), hasLength(1));
    expect(lines, contains('end'));
  });

  test('a missing program is an error, not an exception', () async {
    final code = await runInstaller((
      executable: p.join(temp, 'none'),
      args: [],
      description: 'none',
    ), lines.add, done: 'done');

    // From the shell that was to start it.
    expect(code, 127);
    expect(lines.last, '[ERROR] Installation failed with exit code 127');
  });

  test('a program that the system refuses to start is an error too', () async {
    // Longer than Linux and macOS take: here not even the shell starts.
    final code = await run('echo never', args: ['x' * (3 * 1024 * 1024)]);

    expect(code, -1);
    expect(lines.last, startsWith('[ERROR] ProcessException'));
    expect(lines, isNot(contains('never')));
  });

  // The Docker package starts a daemon that inherits the output.
  test('a service that keeps the output open does not hold it up', () async {
    final pid = File(p.join(temp, 'pid'));
    addTearDown(() => Process.killPid(int.parse(pid.readAsStringSync().trim())));
    final elapsed = Stopwatch()..start();

    final code = await run('echo installed; sleep 30 & echo \$! > ${pid.path}');

    expect(code, 0);
    expect(elapsed.elapsed, lessThan(const Duration(seconds: 10)));
    expect(lines, containsAllInOrder(['installed', '[+] All there!']));
  });

  test('a question ends the installer, for nobody can answer it', () async {
    final pid = File(p.join(temp, 'pid'));

    final code = await run('echo \$\$ > ${pid.path}\n'
            r'echo "Go on? [y/N]"; read -r answer || { echo "no input"; exit 3; }')
        .timeout(const Duration(seconds: 10), onTimeout: () {
      Process.killPid(int.parse(pid.readAsStringSync().trim()));
      fail('it still waits for an answer');
    });

    expect(code, 3);
    expect(lines, containsAllInOrder(['Go on? [y/N]', 'no input']));
  });

  test('all output is there when the program ends at once', () async {
    await run('i=0; while [ \$i -lt 3000 ]; do echo "line \$i"; i=\$((i+1)); done');
    expect(lines, contains('line 2999'));
    expect(lines.last, '[+] All there!');
  });
}
