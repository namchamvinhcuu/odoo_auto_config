// Test HÀNH VI cho wrapper git `lib/services/git_process.dart`: env
// `GIT_TERMINAL_PROMPT=0` phải THẬT SỰ tới được process con, và env của tiến
// trình cha (PATH, HOME, SSH_AUTH_SOCK) KHÔNG bị mất.
//
// Vì sao cần: nếu env này rơi mất, git gặp repo cần credential sẽ CHỜ nhập trên
// stdin. Dialog chạy git đang disable nút đóng ⇒ user phải kill app. Đó là bug
// im lặng: không test nào khác của repo assert env, và không thể quan sát bằng
// cách chạy git thật trong test (không có tty ⇒ git fail sẵn, không phân biệt
// được có env hay không).
//
// Cách đo được mà vẫn thật: wrapper nhận `executable` (thêm vào để giữ git-path
// user tự cấu hình), nên trỏ nó vào chương trình IN RA ENV — `env` trên POSIX,
// `cmd /c set` trên Windows — rồi đọc stdout. Không mock, không đọc source.
//
// Nếu ai đó bỏ `environment: kGitEnvironment` hoặc thêm
// `includeParentEnvironment: false`, các test dưới ĐỎ.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/services/git_process.dart';
import 'package:odoo_auto_config/services/git_service.dart';

import 'support/folders.dart';

/// Chương trình in ra toàn bộ biến môi trường, theo OS.
({String exe, List<String> args}) get _envDumper => Platform.isWindows
    ? (exe: 'cmd', args: ['/c', 'set'])
    : (exe: 'env', args: <String>[]);

/// Tên biến PATH khác case trên Windows (`Path=`) — so sánh không phân biệt hoa
/// thường cho chắc.
bool _hasParentEnv(String out) => out.toLowerCase().contains('path=');

void main() {
  late Directory tmp;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('git_process_env_');
  });

  tearDown(() {
    if (tmp.existsSync()) tmp.deleteSync(recursive: true);
  });

  test('kGitEnvironment khai báo đúng GIT_TERMINAL_PROMPT=0', () {
    expect(kGitEnvironment['GIT_TERMINAL_PROMPT'], '0');
  });

  // Chỉ so dòng của biến đang xét: in cả môi trường ra log là lộ token của máy.
  String? valueOf(String name, String out) => out
      .split(RegExp(r'\r?\n'))
      .where((line) => line.startsWith('$name='))
      .map((line) => line.substring(name.length + 1))
      .firstOrNull;

  // Giới hạn tốc độ thấp: server đứng im thì lệnh tự dừng. LANGUAGE: app tìm chữ
  // tiếng Anh trong output của git.
  const added = {
    'GIT_HTTP_LOW_SPEED_LIMIT': '1',
    'GIT_HTTP_LOW_SPEED_TIME': '300',
    'LANGUAGE': 'en',
  };
  added.forEach((name, value) {
    test('mọi cách chạy git đều có $name=$value', () async {
      final dumper = _envDumper;
      Future<String> output(Process process) =>
          process.stdout.transform(systemEncoding.decoder).join();

      final run = await runGit(dumper.args,
          workingDir: tmp.path, executable: dumper.exe);
      final started = await output(await startGit(dumper.args,
          workingDir: tmp.path, executable: dumper.exe));
      final inCurrentDir = await output(
          await startGitInCurrentDir(dumper.args, executable: dumper.exe));

      expect({
        'runGit': valueOf(name, run.stdout as String),
        'startGit': valueOf(name, started),
        'startGitInCurrentDir': valueOf(name, inCurrentDir),
      }, {
        'runGit': value,
        'startGit': value,
        'startGitInCurrentDir': value,
      });
    });
  });

  // Vài lệnh khác cần mẫu như `:/`: thêm biến này cho mọi lệnh thì chúng lặng lẽ
  // không tìm thấy gì.
  test('literal pathspecs chỉ có khi lệnh đó yêu cầu', () async {
    expect(kLiteralPathspecs, {'GIT_LITERAL_PATHSPECS': '1'});
    expect(kGitEnvironment, isNot(contains('GIT_LITERAL_PATHSPECS')));

    final dumper = _envDumper;
    Future<String?> run(Map<String, String>? environment) async => valueOf(
        'GIT_LITERAL_PATHSPECS',
        (await runGit(dumper.args,
                workingDir: tmp.path,
                executable: dumper.exe,
                environment: environment))
            .stdout as String);
    expect(await run(kLiteralPathspecs), '1');
    expect(await run(null), isNull);
  });

  group('runGitOnFile', () {
    // Script này chỉ in các biến đang xét, không in cả môi trường.
    test('đưa cho git đúng tên file, sau `--`, với đủ môi trường', () async {
      final root = Directory('${tmp.path}/repo')..createSync();
      final git = writeScript('${tmp.path}/git', r'''
printf '%s\0' "$(pwd -P)" "prompt=$GIT_TERMINAL_PROMPT" \
  "limit=$GIT_HTTP_LOW_SPEED_LIMIT" "time=$GIT_HTTP_LOW_SPEED_TIME" \
  "language=$LANGUAGE" "literal=$GIT_LITERAL_PATHSPECS" \
  "path=${PATH:+inherited}" "$@"''');
      GitService.debugOverrideCachedGitPath(git);
      addTearDown(() => GitService.debugOverrideCachedGitPath(null));

      for (final file in const [
        'R&D.txt', '-rf', '--', '*', '[x]', ':(top)x', r'$HOME', '`x`', //
        ' two  spaces ', '"q"', "it's", 'two\nlines', r'back\slash', '100%PATH%',
        'a;b', 'a^b', 'a|b>c', 'tài liệu', '',
      ]) {
        final result =
            await runGitOnFile(['rm', '-q', '-f'], file: file, root: root.path);
        expect((result.stdout as String).split('\x00'), [
          root.resolveSymbolicLinksSync(), //
          'prompt=0', 'limit=1', 'time=300', 'language=en', 'literal=1',
          'path=inherited', 'rm', '-q', '-f', '--', file, '',
        ]);
      }
    });

    // Một shell sẽ trả về mã 127 thay vì ném lỗi. Trên Windows `cmd.exe` đọc
    // `R&D.txt` thành hai lệnh, nên ở đây không được có shell.
    test('không đi qua shell', () async {
      GitService.debugOverrideCachedGitPath('${tmp.path}/no-such-git');
      addTearDown(() => GitService.debugOverrideCachedGitPath(null));
      await expectLater(runGitOnFile(['add'], file: 'a', root: tmp.path),
          throwsA(isA<ProcessException>()));
      expect((await runGit(['add'], workingDir: tmp.path)).exitCode, 127,
          reason: 'mốc so sánh: runGit có shell');
    }, testOn: '!windows');
  });

  test('runGit giải mã stdout theo encoding được truyền', () async {
    final git = writeScript('${tmp.path}/git', r"printf '\351'");
    final result = await runGit([],
        workingDir: tmp.path, executable: git, stdoutEncoding: latin1);
    expect(result.stdout, 'é');
  });

  test('runGit truyền GIT_TERMINAL_PROMPT=0 xuống process con', () async {
    // Arrange
    final dumper = _envDumper;

    // Act
    final result = await runGit(
      dumper.args,
      workingDir: tmp.path,
      executable: dumper.exe,
    );

    // Assert
    final out = result.stdout as String;
    expect(valueOf('GIT_TERMINAL_PROMPT', out), '0',
        reason: 'thiếu env này ⇒ git treo chờ credential và dialog không đóng '
            'được (nút close bị disable khi process còn chạy)');
    expect(_hasParentEnv(out), isTrue,
        reason: 'env cha phải được kế thừa, nếu không git mất PATH/SSH_AUTH_SOCK '
            '⇒ credential helper và ssh-agent ngừng hoạt động');
  });

  test('startGit truyền GIT_TERMINAL_PROMPT=0 xuống process con', () async {
    // Arrange
    final dumper = _envDumper;

    // Act
    final process = await startGit(
      dumper.args,
      workingDir: tmp.path,
      executable: dumper.exe,
    );
    final out = await process.stdout.transform(systemEncoding.decoder).join();
    await process.exitCode;

    // Assert
    expect(valueOf('GIT_TERMINAL_PROMPT', out), '0');
    expect(_hasParentEnv(out), isTrue);
  });

  test(
      'startGitInCurrentDir (dùng cho clone — không có repo để cd vào) cũng '
      'truyền GIT_TERMINAL_PROMPT=0', () async {
    // Arrange
    final dumper = _envDumper;

    // Act
    final process = await startGitInCurrentDir(
      dumper.args,
      executable: dumper.exe,
    );
    final out = await process.stdout.transform(systemEncoding.decoder).join();
    await process.exitCode;

    // Assert — clone repo private là đúng ca dễ prompt nhất, nên nhánh này
    // không được hở.
    expect(valueOf('GIT_TERMINAL_PROMPT', out), '0');
    expect(_hasParentEnv(out), isTrue);
  });

  test('runGit chạy đúng trong workingDir được truyền', () async {
    // Arrange — đảm bảo wrapper không âm thầm chạy ở cwd của app (sai repo).
    final marker = Directory('${tmp.path}/marker')..createSync();
    final dumper = Platform.isWindows
        ? (exe: 'cmd', args: ['/c', 'cd'])
        : (exe: 'pwd', args: <String>[]);

    // Act
    final result = await runGit(
      dumper.args,
      workingDir: marker.path,
      executable: dumper.exe,
    );

    // Assert — macOS: /var là symlink của /private/var nên so sánh phần cuối.
    expect((result.stdout as String).trim(), endsWith('marker'));
  });
}
