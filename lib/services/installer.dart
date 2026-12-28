import 'dart:convert';
import 'dart:io';

import 'command_runner.dart';
import 'platform_service.dart';

typedef InstallCommand = ({
  String executable,
  List<String> args,
  String description
});

/// Runs [cmd] and hands over its output as it comes, then [done] or [failed].
/// Returns the exit code, or -1 when the command could not run; never throws.
Future<int> runInstaller(
  InstallCommand cmd,
  void Function(String line) onOutput, {
  required String done,
  String failed = 'Installation failed',
}) async {
  onOutput('[+] Running: ${cmd.description}');
  onOutput('');
  try {
    final process = await Process.start(
      // The PATH of an app opened from Finder does not have Homebrew.
      cmd.executable == 'brew' ? await PlatformService.brewPath : cmd.executable,
      cmd.args,
      runInShell: true,
    );
    // Nobody can answer here: a question must end the installer, not hold it.
    process.stdin.close().ignore();

    var lastLine = '';
    Future<void> read(Stream<List<int>> stream, String prefix) => stream
            .transform(const Utf8Decoder(allowMalformed: true))
            .forEach((data) {
          for (final line in data.split('\n')) {
            final cleaned = CommandRunner.cleanLine(line);
            if (cleaned == null) continue;
            if (cleaned == CommandRunner.spinnerPlaceholder &&
                lastLine == cleaned) {
              continue;
            }
            lastLine = cleaned;
            onOutput('$prefix$cleaned');
          }
        });
    final output = Future.wait(
        [read(process.stdout, ''), read(process.stderr, '[WARN] ')]);
    final exitCode = await process.exitCode;
    // A service that the installer started can keep the output open.
    await output.timeout(const Duration(seconds: 2), onTimeout: () => const []);

    onOutput('');
    onOutput(exitCode == 0
        ? '[+] $done'
        : '[ERROR] $failed with exit code $exitCode');
    return exitCode;
  } catch (e) {
    onOutput('[ERROR] $e');
    return -1;
  }
}
