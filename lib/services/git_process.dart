import 'dart:convert';
import 'dart:io';
import 'git_service.dart';

/// Environment applied to every git invocation.
///
/// `GIT_TERMINAL_PROMPT=0` makes git fail fast instead of blocking on an
/// interactive credential prompt. Dialogs that run git disable their close button
/// while the process is alive, so a git process waiting on stdin leaves the
/// dialog impossible to dismiss — the user has to kill the app.
///
/// Credential helpers and the macOS keychain keep working: this disables only the
/// *terminal* prompt, and the parent environment (PATH, HOME, SSH_AUTH_SOCK) is
/// still inherited because [Process.run] includes it by default.
///
/// Caveat: it does not cover a passphrase prompt coming from `ssh` itself.
///
/// Documented exception: the `git --version` probes in `GitService` stay outside
/// these helpers. They run before we know whether git exists or where it lives,
/// touch no repo and no network, and so cannot prompt for anything.
///
/// The low-speed limit ends a transfer over http that stands still for 5 minutes;
/// without it a stalled server locks the dialog for good. Not shorter: a server
/// that is still preparing a big clone may be silent for a while. It does not
/// cover ssh remotes.
///
/// `LANGUAGE`: some callers look for English words in git's output.
const Map<String, String> kGitEnvironment = {
  'GIT_TERMINAL_PROMPT': '0',
  'GIT_HTTP_LOW_SPEED_LIMIT': '1',
  'GIT_HTTP_LOW_SPEED_TIME': '300',
  'LANGUAGE': 'en',
};

/// Without it a folder called `[x]` is a pattern that also matches `x`.
///
/// Never add it to [kGitEnvironment]: other commands use patterns like `:/`.
const Map<String, String> kLiteralPathspecs = {'GIT_LITERAL_PATHSPECS': '1'};

/// [text] with the user and password taken out of its http(s) addresses. An older
/// version of the app stored the token in the remote URL, and git repeats that one
/// in some messages.
String withoutUserInfo(String text) => text.replaceAllMapped(
      RegExp(r'(https?://)[^/\s]*@'),
      (m) => m[1]!,
    );

/// Run a git command on exactly one [file] that `git status` listed, given
/// relative to [root].
///
/// No shell: on Windows `cmd.exe` would read a name like `R&D.txt` as two
/// commands, and git would work on another file.
Future<ProcessResult> runGitOnFile(
  List<String> command, {
  required String file,
  required String root,
}) async {
  return Process.run(
    await GitService.gitPath,
    [...command, '--', file],
    workingDirectory: root,
    runInShell: false,
    environment: {...kGitEnvironment, ...kLiteralPathspecs},
  );
}

/// Run a git command with file names or free text, and hand over its output line
/// by line. Returns the exit code.
///
/// No shell, for the same reason as [runGitOnFile]. Lists of files belong in
/// [input], the standard input: a command line has a maximum length. Do not pass
/// [kLiteralPathspecs] to a commit, its hooks would get it too.
Future<int> runGitWithInput(
  List<String> args, {
  required String root,
  String input = '',
  Map<String, String> environment = const {},
  required void Function(String line) onOutput,
}) async {
  final process = await Process.start(
    await GitService.gitPath,
    args,
    workingDirectory: root,
    runInShell: false,
    environment: {...kGitEnvironment, ...environment},
  );
  final exitCode = followProcess(process, onOutput);
  try {
    process.stdin.add(utf8.encode(input));
    await process.stdin.close();
  } on IOException {
    // Git ended before it read everything; its exit code and output say why.
  }
  return exitCode;
}

/// Hand over the output of [process] line by line. Returns the exit code only
/// once all of it was handed over: a result line written right after
/// `process.exitCode` can come before the last lines, or miss them. Secrets in
/// addresses are taken out, see [withoutUserInfo].
Future<int> followProcess(
  Process process,
  void Function(String line) onOutput,
) async {
  Future<void> read(Stream<List<int>> stream) => stream
      .transform(const Utf8Decoder(allowMalformed: true))
      .transform(const LineSplitter())
      .forEach((line) => onOutput(withoutUserInfo(line)));
  final output = Future.wait([read(process.stdout), read(process.stderr)]);
  final exitCode = await process.exitCode;
  // A program that a hook left running can keep the output open.
  await output.timeout(const Duration(seconds: 2), onTimeout: () => const []);
  return exitCode;
}

/// Run a git command to completion.
///
/// Use this instead of calling [Process.run] with git directly. It is the one
/// place that pins two things every git call needs: `runInShell` (cross-platform
/// process safety) and [kGitEnvironment]. Adding a raw `Process.run('git', ...)`
/// re-opens the hanging-dialog bug for that call site only, which is exactly the
/// kind of drift that is hard to spot in review.
///
/// Pass [executable] when the git binary is a user-configured path rather than
/// the default resolution (see `GitService.gitPath`). Grepping for the
/// literal `'git'` will not find those call sites — that is how two of them were
/// missed the first time.
///
/// Leaving [executable] unset resolves `GitService.gitPath` instead of the bare
/// `'git'` literal this used to default to — a GUI-launched build has no
/// `~/.zshrc` PATH, and bare `'git'` there can resolve to a broken system stub
/// even when a working git sits elsewhere (see the comment on `gitPath`).
///
/// Pass [shell] false when [args] hold a branch name: it may contain `&`, which
/// `cmd.exe` on Windows reads as the end of the command.
///
/// The error output comes without secrets in addresses, see [withoutUserInfo].
Future<ProcessResult> runGit(
  List<String> args, {
  required String workingDir,
  String? executable,
  Map<String, String>? environment,
  Encoding stdoutEncoding = systemEncoding,
  bool shell = true,
}) async {
  // Caller [environment] goes AFTER kGitEnvironment so it can override it.
  // Use it for secrets (see GitTokenService.authEnv) — never put them in args.
  final result = await Process.run(
    executable ?? await GitService.gitPath,
    args,
    workingDirectory: workingDir,
    runInShell: shell,
    environment: {...kGitEnvironment, ...?environment},
    stdoutEncoding: stdoutEncoding,
  );
  return ProcessResult(
    result.pid,
    result.exitCode,
    result.stdout,
    withoutUserInfo(result.stderr as String),
  );
}

/// Start a git command for streaming stdout/stderr. Same contract as [runGit].
Future<Process> startGit(
  List<String> args, {
  required String workingDir,
  String? executable,
  bool shell = true,
}) async {
  return Process.start(
    executable ?? await GitService.gitPath,
    args,
    workingDirectory: workingDir,
    runInShell: shell,
    environment: kGitEnvironment,
  );
}

/// Start a git command that is NOT scoped to an existing repo — `clone`, where the
/// destination is already an absolute path — and so has no working dir to run in.
///
/// Separate from [startGit] on purpose: making `workingDir` optional there would
/// let a repo-scoped command silently run in the app's own directory, against the
/// wrong repo. Reach for this only when there is genuinely no repo yet.
Future<Process> startGitInCurrentDir(
  List<String> args, {
  String? executable,
}) async {
  return Process.start(
    executable ?? await GitService.gitPath,
    args,
    runInShell: true,
    environment: kGitEnvironment,
  );
}
