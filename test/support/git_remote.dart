// Remote thật (repo bare trong cùng thư mục tạm) cho `GitRepo`, và những gì một lần bị
// từ chối không được đổi.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/services/git_branch_service.dart';
import 'package:odoo_auto_config/services/git_service.dart';
import 'package:path/path.dart' as p;

import 'folders.dart';
import 'git_repo.dart';

/// Cho [GitRemote.beforeGit]: `git [command]` xong ngay, còn [lateLine] tới sau đó. Dòng
/// này không phải UTF-8 và không có ký tự xuống dòng.
String lateOutput(String command) => '''
[ "\$1" != '$command' ] || { (sleep 0.4; printf 'late \\377' >&2) & exit 0; }''';

const lateLine = 'late \uFFFD';

/// Một lệnh git đang bị giữ lại, xem [GitRemote.hold].
class HeldGit {
  HeldGit._(this._dir);

  final String _dir;

  bool get reached => File(p.join(_dir, 'reached')).existsSync();

  void release() => fill(_dir, {'go': ''});
}

extension GitRemote on GitRepo {
  String remotePath([String name = 'origin']) => p.join(temp, '$name.git');

  /// Thêm một remote trống.
  Future<void> addRemote([String name = 'origin']) async {
    await run(['init', '-q', '--bare', remotePath(name)]);
    await run(['remote', 'add', name, remotePath(name)]);
  }

  /// `main` (đang đứng), `dev` và `work`, mỗi nhánh một commit riêng, đều có upstream
  /// trên origin.
  static Future<GitRepo> withBranches() async {
    final repo = await GitRepo.create(committed: {'a': '1\n', 'dirty': '1\n'});
    await repo.addRemote();
    for (final branch in ['dev', 'work']) {
      await repo.run(['checkout', '-q', '-b', branch, 'main']);
      await repo.commit({'$branch.txt': '$branch\n'});
    }
    await repo.run(['checkout', '-q', 'main']);
    await repo.run(['push', '-q', '-u', 'origin', 'main', 'dev', 'work']);
    return repo;
  }

  /// Người khác push một commit lên [branch] của [remote]. Trả về commit đó; repo này
  /// chưa biết gì.
  Future<String> commitOnRemote(String branch, Map<String, String> files,
      {String remote = 'origin'}) async {
    final other = p.join(temp, 'other-$remote');
    if (!Directory(other).existsSync()) {
      await run(['clone', '-q', remotePath(remote), other]);
    }
    await run(['fetch', '-q', 'origin'], dir: other);
    final known = (await run(
            ['for-each-ref', 'refs/remotes/origin/$branch'], dir: other))
        .isNotEmpty;
    await run([
      'checkout', '-q', '--detach', //
      known ? 'refs/remotes/origin/$branch' : 'HEAD',
    ], dir: other);
    await commit(files, dir: other);
    await run(['push', '-q', 'origin', 'HEAD:refs/heads/$branch'], dir: other);
    return sha('HEAD', dir: other);
  }

  Future<String> sha(String ref, {String? dir}) async =>
      (await run(['rev-parse', '--verify', '$ref^{commit}'], dir: dir)).trim();

  /// Tên đầy đủ của ref → commit, của repo này hoặc của repo ở [dir].
  Future<Map<String, String>> refs({String? dir}) async => {
        for (final line in (await run(
                ['for-each-ref', '--format=%(refname) %(objectname)'],
                dir: dir))
            .split('\n'))
          if (line.isNotEmpty) line.split(' ')[0]: line.split(' ')[1],
      };

  Future<Map<String, String>> remoteRefs([String name = 'origin']) =>
      refs(dir: remotePath(name));

  /// Tên đầy đủ của nhánh đang đứng, hoặc commit khi không ở nhánh nào.
  Future<String> head() async =>
      (await run(['rev-parse', '--symbolic-full-name', 'HEAD'])).trim() == 'HEAD'
          ? sha('HEAD')
          : (await run(['symbolic-ref', 'HEAD'])).trim();

  /// Thư mục làm việc, index, HEAD, stash và việc đang làm dở; không có các ref.
  Future<Object> workState() async => [
        files(),
        await run(['ls-files', '-s', '-z']),
        await run(['status', '--porcelain', '-z']),
        await head(),
        await run(['stash', 'list', '--format=%H %gs']),
        for (final name in _unfinished)
          FileSystemEntity.typeSync(path('.git/$name')).toString(),
      ];

  /// Mọi thứ một lần bị từ chối không được đổi, kể cả trên các remote.
  Future<Object> everything() async => [
        await workState(),
        await refs(),
        for (final name in (await run(['remote'])).split('\n'))
          if (name.isNotEmpty) await remoteRefs(name),
      ];

  Future<String> subject(String ref) async =>
      (await run(['log', '-1', '--format=%s', ref])).trim();

  /// Commit cha của [ref].
  Future<List<String>> parents(String ref) async =>
      (await run(['log', '-1', '--format=%P', ref])).trim().split(' ');

  /// Nhánh [branch] biến mất trên origin; repo này chưa biết.
  Future<void> dropOnRemote(String branch) =>
      run(['update-ref', '-d', 'refs/heads/$branch'], dir: remotePath());

  /// Từ giờ không tới được origin, cho tới [online].
  void offline() => Directory(remotePath()).renameSync('${remotePath()}.away');

  void online() => Directory('${remotePath()}.away').renameSync(remotePath());

  /// Clone [args] của origin vào `<temp>/clone`. Qua `file://`, vì git bỏ qua
  /// `--depth` khi remote là một path. Trả về path của nó.
  Future<String> cloneOrigin(List<String> args) async {
    final dir = p.join(temp, 'clone');
    await run(['clone', '-q', ...args, 'file://${remotePath()}', dir]);
    return dir;
  }

  /// Từ giờ `git [command]` của app luôn thất bại với [reason].
  void breakGit(String command, {String reason = 'fatal: broken'}) =>
      GitService.debugOverrideCachedGitPath(
          writeScript(p.join(temp, 'broken', 'git'), '''
[ "\$1" != '$command' ] || { echo '$reason' >&2; exit 128; }
exec '$git' "\$@"'''));

  /// Từ giờ, trước mỗi lệnh git của app là [body] (`sh`, với tham số của git).
  void beforeGit(String body) => GitService.debugOverrideCachedGitPath(
      writeScript(p.join(temp, 'before', 'git'), "$body\nexec '$git' \"\$@\""));

  /// Từ giờ `git [command]` của app đứng chờ trước khi làm gì, tới [HeldGit.release].
  HeldGit hold(String command) {
    final held = HeldGit._(p.join(temp, 'held'));
    fill(temp, {'held/.keep': ''});
    beforeGit('''
[ "\$1" != '$command' ] || {
  : > '${held._dir}/reached'
  while [ -d '${held._dir}' ] && [ ! -e '${held._dir}/go' ]; do sleep 0.02; done
}''');
    return held;
  }

  /// Hook `sh` của repo này.
  void hook(String name, String body) =>
      writeScript(path('.git/hooks/$name'), body);

  /// Tag [name] ở một commit không nhánh nào có.
  Future<String> strayTag(String name) async {
    final tree = (await run(['rev-parse', 'main^{tree}'])).trim();
    final commit = (await run(['commit-tree', '-m', 'stray', tree])).trim();
    await run(['tag', name, commit]);
    return commit;
  }
}

const _unfinished = [
  'MERGE_HEAD', 'CHERRY_PICK_HEAD', 'REVERT_HEAD', //
  'rebase-merge', 'rebase-apply', 'sequencer',
];

/// Repo đang đứng ở `work`, dừng giữa một việc. Khi `git am`, hay một việc đã giải
/// xong xung đột, thì index không còn dấu vết nào của nó.
const unfinishedWork = [
  'a merge with a conflict',
  'a merge that is resolved but not committed',
  'a rebase',
  'a git am',
  'a cherry-pick with a conflict',
  'a resolved cherry-pick',
  'a resolved revert',
  'a stash pop with a conflict',
];

/// Dừng [repo] (của [GitRemote.withBranches]) giữa [what], bắt đầu từ nhánh `work`.
Future<void> leaveUnfinished(GitRepo repo, String what) async {
  await repo.run(['checkout', '-q', '-b', 'clash', 'main']);
  await repo.commit({'a': 'theirs\n'});
  await repo.run(['format-patch', '-q', '-1', '-o', repo.temp]);
  await repo.run(['checkout', '-q', 'work']);
  await repo.commit({'a': 'ours\n'});
  Future<void> stops(List<String> args) => repo.run(args, fails: true);
  // Giữ bản của mình: index lại giống hệt HEAD.
  Future<void> resolve() async {
    repo.write('a', 'ours\n');
    await repo.run(['add', 'a']);
  }

  switch (what) {
    case 'a merge with a conflict':
      await stops(['merge', 'clash']);
    case 'a merge that is resolved but not committed':
      await stops(['merge', 'clash']);
      await resolve();
    case 'a rebase':
      await stops(['rebase', 'clash']);
    case 'a git am':
      await stops(['am', p.join(repo.temp, '0001-c.patch')]);
    case 'a cherry-pick with a conflict':
      await stops(['cherry-pick', 'clash']);
    case 'a resolved cherry-pick':
      await stops(['cherry-pick', 'clash']);
      await resolve();
    case 'a resolved revert':
      final old = await repo.sha('HEAD');
      await repo.commit({'a': 'ours again\n'});
      await stops(['revert', '--no-edit', old]);
      repo.write('a', 'ours again\n');
      await repo.run(['add', 'a']);
    case 'a stash pop with a conflict':
      repo.write('a', 'wip\n');
      await repo.run(['stash', '-q']);
      await repo.commit({'a': 'newer\n'});
      await stops(['stash', 'pop']);
    default:
      fail('Không biết: $what');
  }
}

Matcher throwsHeadProblem(HeadProblemKind kind,
        {required String expected, String? actual}) =>
    throwsA(isA<HeadProblem>()
        .having((e) => e.kind, 'kind', kind)
        .having((e) => e.expected, 'expected', expected)
        .having((e) => e.actual, 'actual', actual ?? anything));
