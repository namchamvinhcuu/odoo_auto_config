// Fake pkexec, systemctl, docker, ... for the code that installs or starts things.
// Only inside `runWithFakeGh`: the PATH can only be set for a new process.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/services/git_service.dart';
import 'package:odoo_auto_config/services/platform_service.dart';
import 'package:odoo_auto_config/services/python_checker_service.dart';
import 'package:path/path.dart' as p;

import 'fake_gh.dart';
import 'folders.dart';

/// Every program that could change this machine, and those whose answer would
/// depend on it.
const _tools = [
  'pkexec', 'systemctl', 'docker', 'brew', 'winget', 'powershell', 'open', //
  'sudo', 'apt', 'dnf', 'mkcert', 'git', 'code', 'python3', 'which', //
  'xdg-open', 'lsof',
];

final _bin = p.join(fakeGhRoot, 'bin');
final _answers = Directory(p.join(fakeGhRoot, 'answers'));
final _calls = File(p.join(fakeGhRoot, 'calls.log'));
final _unexpected = File(p.join(fakeGhRoot, 'unexpected.log'));

/// `$root` in every script: a folder that is empty at the start of each test.
final toolState = Directory(p.join(fakeGhRoot, 'state'));

/// [tool] answers with [script] (`sh`, with its arguments) until the end of the test.
void answer(String tool, String script) {
  if (!_tools.contains(tool)) throw ArgumentError.value(tool, 'tool');
  fill(_answers.path, {tool: script});
}

/// The calls so far, such as `pkexec apt install -y git`.
List<String> calls([String? tool]) => _calls.existsSync()
    ? [
        for (final line in _calls.readAsLinesSync())
          if (tool == null || line.split(' ').first == tool) line,
      ]
    : [];

bool stateHas(String name) => File(p.join(toolState.path, name)).existsSync();

/// Through [fill], because `requireFakeGh` hides every file named `gh` from the app.
void setState(String name) => fill(toolState.path, {name: ''});

void clearState(String name) =>
    File(p.join(toolState.path, name)).deleteSync();

/// For a script: says `reached`, then waits (at most 20 s) for [release].
const hold = r': > "$root/reached"; n=0; '
    r'while [ ! -e "$root/go" ] && [ $n -lt 400 ]; do sleep 0.05; n=$((n+1)); done';

bool get reached => stateHas('reached');

void release() => setState('go');

/// Output that is not UTF-8, as an old locale or a cut line gives it.
const latin1Line = r"printf 'caf\351 ok\n'";
const latin1Shown = 'caf\uFFFD ok';

/// In `main`. A test stops when a real program could be reached, and fails when the
/// app calls one that has no answer.
void requireFakeTools() {
  requireFakeGh();

  setUp(() {
    for (final tool in _tools) {
      writeScript(p.join(_bin, tool), '''
root='${toolState.path}'
echo "$tool \$*" >> '${_calls.path}'
if [ -e '${_answers.path}/$tool' ]; then . '${_answers.path}/$tool'; exit; fi
echo "$tool \$*" >> '${_unexpected.path}'
echo "no answer for $tool" >&2
exit 99''');
      final found = Process.runSync('/bin/sh', ['-c', 'command -v $tool']);
      if ((found.stdout as String).trim() != p.join(_bin, tool)) {
        throw StateError('the real $tool: ${found.stdout}');
      }
    }
    for (final dir in [_answers, toolState]) {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
      dir.createSync();
    }
    for (final file in [_calls, _unexpected]) {
      if (file.existsSync()) file.deleteSync();
    }
    GitService.debugOverrideCachedGitPath(null);
    final candidates = PythonCheckerService.candidates;
    addTearDown(() => PythonCheckerService.candidates = candidates);
    PythonCheckerService.candidates = () => [p.join(_bin, 'python3')];
    // Decided once per process, from files of this machine.
    expect(PlatformService.linuxPackageManager, isNotNull);
  });

  tearDown(() {
    // Opened directly: the paths below would be in the folder of the repo.
    if (fakeGhRoot.isEmpty) return;
    release();
    expect(
        _unexpected.existsSync() ? _unexpected.readAsStringSync() : '', isEmpty);
  });
}

/// A machine where a tool is there when `state/<name>` exists: git, python, code, gh
/// and docker. The daemon of docker runs when `state/daemon` exists.
void fakeMachine({List<String> installed = const []}) {
  answer('git', r'[ -e "$root/git" ] && echo git version 2.43.0');
  answer('python3', r'''
[ -e "$root/python" ] || exit 127
case "$*" in
  --version) echo Python 3.12.1 ;;
  "-m pip --version") echo pip 24.0 ;;
esac''');
  answer('which', r'''
case "$1" in
  code) [ -e "$root/code" ] ;;
  *) command -v "$1" ;;
esac''');
  answer('docker', r'''
[ -e "$root/docker" ] || exit 127
case "$1" in
  --version) echo Docker version 27.0 ;;
  info) [ -e "$root/daemon" ] || { echo "Cannot connect to the Docker daemon" >&2; exit 1; } ;;
  *) exit 1 ;;
esac''');
  ghAnswers('[ -e "${toolState.path}/gh" ]');
  installed.forEach(setState);
}

/// What `pkexec` installs, by the text of its command. [fails]: these exit with 100
/// and install nothing. [unseen]: these exit with 0, but the app does not find them.
/// Each command that ran is a line of [installs].
void fakeInstaller(
        {List<String> fails = const [], List<String> unseen = const []}) =>
    answer('pkexec', '''
case "\$*" in
  *docker*) name=docker ;;
  *python3*) name=python ;;
  *vscode*) name=code ;;
  *" gh") name=gh ;;
  *"dnf install -y gh"*) name=gh ;;
  *" git") name=git ;;
  *) exit 98 ;;
esac
echo \$name >> "\$root/installs"
case " ${fails.join(' ')} " in *" \$name "*) echo "E: broken \$name" >&2; exit 100 ;; esac
case " ${unseen.join(' ')} " in *" \$name "*) exit 0 ;; esac
: > "\$root/\$name"''');

List<String> installs() {
  final file = File(p.join(toolState.path, 'installs'));
  return file.existsSync() ? file.readAsLinesSync() : [];
}
