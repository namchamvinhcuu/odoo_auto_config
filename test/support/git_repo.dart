// Repo git thật trong một thư mục tạm, cho test của những đoạn code gọi git.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/services/git_service.dart';
import 'package:path/path.dart' as p;

import 'folders.dart';

/// Một repo mới ở `<temp>/repo`. Cho tới hết test, app cũng chạy git qua [git]: một
/// script không đọc config git của máy và ghi lại môi trường của từng lệnh. Index mà
/// app tự chọn (`GIT_INDEX_FILE`) vẫn được dùng.
class GitRepo {
  GitRepo._(this.temp, this.git);

  /// Thư mục tạm, đã bỏ link (`/var` → `/private/var` trên macOS).
  final String temp;
  final String git;

  late final String root = p.join(temp, 'repo');

  File get _envLog => File(p.join(temp, 'env.log'));

  static Future<GitRepo> create({Map<String, String> committed = const {}}) async {
    final dir = Directory.systemTemp.createTempSync('git_repo_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final temp = dir.resolveSymbolicLinksSync();
    fill(temp, {
      'gitconfig': '[user]\nname = Test\nemail = test@example.com\n'
          '[init]\ndefaultBranch = main\n[protocol "file"]\nallow = always\n',
      'repo/.keep': '',
    });
    File(p.join(temp, 'repo/.keep')).deleteSync();
    final git = writeScript(p.join(temp, 'bin', 'git'), '''
unset GIT_DIR GIT_WORK_TREE
[ "\$GIT_INDEX_FILE" = '${Platform.environment['GIT_INDEX_FILE'] ?? ''}' ] && unset GIT_INDEX_FILE
export GIT_CONFIG_GLOBAL='$temp/gitconfig' GIT_CONFIG_NOSYSTEM=1
echo "\$1 literal=\$GIT_LITERAL_PATHSPECS" >> '$temp/env.log'
exec git "\$@"''');
    GitService.debugOverrideCachedGitPath(git);
    addTearDown(() => GitService.debugOverrideCachedGitPath(null));
    final repo = GitRepo._(temp, git);
    await repo.run(['init', '-q']);
    if (committed.isNotEmpty) await repo.commit(committed);
    return repo;
  }

  /// Chạy git trong [dir] (mặc định: [root]) và trả về stdout.
  Future<String> run(List<String> args, {String? dir, bool fails = false}) async {
    final result = await Process.run(git, args,
        workingDirectory: dir ?? root, stdoutEncoding: utf8);
    if ((result.exitCode != 0) != fails) {
      fail('git ${args.join(' ')} → ${result.exitCode}: ${result.stderr}');
    }
    return result.stdout as String;
  }

  Future<void> commit(Map<String, String> files, {String? dir}) async {
    fill(dir ?? root, files);
    await run(['add', '-A'], dir: dir);
    await run(['commit', '-q', '-m', 'c'], dir: dir);
  }

  String path(String name) => p.join(root, name);

  void write(String name, String text) => fill(root, {name: text});

  void delete(String name) => File(path(name)).deleteSync();

  void link(String name, String target) => Link(path(name)).createSync(target);

  /// `git status`, mỗi thay đổi một phần tử; tên cũ của rename là một phần tử riêng.
  Future<List<String>> status() async =>
      (await run(['status', '--porcelain', '-z']))
          .split('\x00')
          .where((f) => f.isNotEmpty)
          .toList();

  /// Các file trong thư mục làm việc, không tính `.git` của chính repo này.
  Map<String, String> files() =>
      snapshot(root)..removeWhere((name, _) => name == '.git' || name.startsWith('.git/'));

  /// Mọi thứ một lần bị từ chối không được đổi: đĩa, index và commit.
  Future<Object> state() async => [
        files(),
        await run(['ls-files', '-s', '-z']),
        await run(['status', '--porcelain', '-z']),
        await run(['for-each-ref']),
      ];

  /// Các lệnh git từ lần gọi trước, vd `clean literal=1`.
  List<String> takeCommands() {
    final lines = _envLog.readAsLinesSync();
    _envLog.writeAsStringSync('');
    return lines;
  }
}
