// Module nào trong `addons/` publish được, trên repo thật. Regression test cho bug B-M7
// (submodule và worktree bị coi là chưa có git) và B-M8 (publish hỏng thì không làm tiếp
// được). Dialog: `publish_modules_dialog_test.dart`.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/services/module_publish_service.dart';
import 'package:path/path.dart' as p;

import 'support/folders.dart';
import 'support/git_repo.dart';

const _url = 'https://github.com/org/mod.git';

void main() {
  late GitRepo repo;
  late String module;

  Future<void> git(List<String> args) => repo.run(args, dir: module);

  /// Những gì app để lại khi push hỏng.
  Future<void> failedPublish({String url = _url}) async {
    await git(['init', '-q']);
    await git(['add', '-A']);
    await git(['commit', '-q', '-m', 'Initial commit']);
    await git(['remote', 'add', 'origin', url]);
  }

  /// Ghi vào `~/.gitconfig` của người dùng.
  Future<void> userConfig(String key, String value) => repo.run([
        'config', '--file', p.join(repo.temp, 'gitconfig'), key, value, //
      ]);

  setUp(() async {
    // Module nằm trong một repo khác, như trong một project có git.
    repo = await GitRepo.create(committed: {'mod/a.py': '1\n'});
    module = repo.path('mod');
  });

  group('stateOf', () {
    Future<ModuleGitState> state() async {
      final before = snapshot(module);
      final state = await ModulePublishService.stateOf(module, _url);
      expect(snapshot(module), before);
      return state;
    }

    test('none: no .git', () async {
      expect(await state(), ModuleGitState.none);
    });

    for (final (what, make) in <(String, Future<void> Function())>[
      ('only git init', () => git(['init', '-q'])),
      ('a failed push', failedPublish),
      (
        'the branch is still called master',
        () async {
          await failedPublish();
          await git(['branch', '-M', 'master']);
        },
      ),
      (
        'two tries',
        () async {
          await failedPublish();
          await git(['commit', '-q', '--allow-empty', '-m', 'Initial commit']);
        },
      ),
      (
        'a token in the url',
        () => failedPublish(url: 'https://fake-token@github.com/org/mod.git'),
      ),
      (
        'a name and a token in the url',
        () =>
            failedPublish(url: 'https://x:fake-token@github.com/org/mod.git'),
      ),
      // Cấu hình hay gặp: luôn đi qua ssh. `git remote -v` in URL đã đổi.
      for (final key in ['insteadOf', 'pushInsteadOf'])
        (
          'the user goes through ssh ($key)',
          () async {
            await failedPublish();
            await userConfig('url.git@github.com:.$key', 'https://github.com/');
          },
        ),
      // `git remote -v` cũng in các remote này, có khi không có URL.
      for (final (what, start) in <(String, Future<void> Function())>[
        ('only git init', () => git(['init', '-q'])),
        ('a failed push', failedPublish),
      ])
        (
          '$what, and the user has settings for remotes',
          () async {
            await start();
            await userConfig('remote.origin.prune', 'true');
            await userConfig('remote.upstream.fetch',
                '+refs/heads/*:refs/remotes/upstream/*');
            await userConfig('remote.mirror.url', 'https://example.com/m.git');
          },
        ),
      (
        'a hook of the user adds a prefix to the message',
        () async {
          writeScript(p.join(repo.temp, 'hooks', 'commit-msg'),
              'printf "[ABC-1] %s\\n" "\$(cat "\$1")" > "\$1"');
          await userConfig('core.hooksPath', p.join(repo.temp, 'hooks'));
          await failedPublish();
          expect(await repo.run(['log', '--format=%s'], dir: module),
              '[ABC-1] Initial commit\n');
        },
      ),
    ]) {
      test('unfinished: $what', () async {
        await make();
        expect(await state(), ModuleGitState.unfinished);
      });
    }

    for (final (what, make) in <(String, Future<void> Function())>[
      (
        'a submodule or worktree',
        () async {
          Directory(module).deleteSync(recursive: true);
          await repo.run(['worktree', 'add', '-q', '-b', 'side', module]);
        },
      ),
      (
        'a broken link',
        () async => Link(p.join(module, '.git')).createSync('gone'),
      ),
      (
        // Không được lấy nhầm repo bên ngoài, dù nó trông như một lần publish hỏng.
        'a .git that is no repo',
        () async {
          await repo.run(['commit', '-q', '--amend', '-m', 'Initial commit']);
          await repo.run(['remote', 'add', 'origin', _url]);
          Directory(p.join(module, '.git')).createSync();
        },
      ),
      (
        // App đặt origin ngay sau commit, nên đây là repo của người dùng.
        'one "Initial commit", no remote, and pending work',
        () async {
          await failedPublish();
          await git(['remote', 'remove', 'origin']);
          fill(module, {'wip.py': 'wip\n'});
        },
      ),
      (
        'another repo as origin',
        () => failedPublish(url: 'https://github.com/other/mod.git'),
      ),
      (
        'another repo as origin, no commit yet',
        () async {
          await git(['init', '-q']);
          await git(['remote', 'add', 'origin', 'https://github.com/o/m.git']);
        },
      ),
      (
        'another repo to push to',
        () async {
          await failedPublish();
          await git([
            'remote', 'set-url', '--push', 'origin', //
            'https://github.com/other/mod.git',
          ]);
        },
      ),
      (
        'a second remote',
        () async {
          await failedPublish();
          await git(['remote', 'add', 'upstream', _url]);
        },
      ),
      (
        'a remote of another name',
        () async {
          await failedPublish();
          await git(['remote', 'rename', 'origin', 'mine']);
        },
      ),
      (
        'a second branch',
        () async {
          await failedPublish();
          await git(['branch', 'dev']);
        },
      ),
      (
        'only a tag',
        () async {
          await failedPublish();
          await git(['tag', 'v1']);
          await git(['update-ref', '-d', 'refs/heads/main']);
        },
      ),
      (
        'a stash',
        () async {
          await failedPublish();
          fill(module, {'a.py': '2\n'});
          await git(['stash', '-q']);
        },
      ),
      (
        'a published module',
        () async {
          await failedPublish();
          await git(['update-ref', 'refs/remotes/origin/main', 'HEAD']);
        },
      ),
      (
        'a detached HEAD with further commits',
        () async {
          await failedPublish();
          await git(['checkout', '-q', '--detach']);
          await git(['commit', '-q', '--allow-empty', '-m', 'work']);
        },
      ),
      (
        'a new branch without a commit',
        () async {
          await failedPublish();
          await git(['checkout', '-q', '--orphan', 'new']);
        },
      ),
      (
        'a commit of somebody else on top',
        () async {
          await failedPublish();
          await git(['commit', '-q', '--allow-empty', '-m', 'work']);
        },
      ),
      (
        'a commit of somebody else below',
        () async {
          await git(['init', '-q']);
          await git(['commit', '-q', '--allow-empty', '-m', 'work']);
          await failedPublish();
        },
      ),
    ]) {
      test('other: $what', () async {
        await make();
        expect(await state(), ModuleGitState.other);
      });
    }

    test('throws for a folder that cannot be entered', () async {
      lockFolder(module, mode: '000');
      await expectLater(ModulePublishService.stateOf(module, _url),
          throwsA(isA<FileSystemException>()));
    });
  });

  test('nothingToCommit', () async {
    Future<bool> nothing() => ModulePublishService.nothingToCommit(module);
    await git(['init', '-q']);
    expect(await nothing(), isFalse, reason: 'không có commit nào');
    await failedPublish();
    expect(await nothing(), isTrue);
    fill(module, {'a.py': '2\n'});
    expect(await nothing(), isTrue, reason: 'chưa `git add`');
    await git(['add', '-A']);
    expect(await nothing(), isFalse);
  });
}
