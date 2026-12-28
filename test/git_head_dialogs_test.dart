// Các dialog pull, push, publish và chuyển nhánh trên repo thật: chúng chỉ làm trên nhánh
// mà người dùng đã thấy. Kèm câu báo lỗi ở ba ngôn ngữ.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/l10n/app_localizations.dart';
import 'package:odoo_auto_config/models/workspace_info.dart';
import 'package:odoo_auto_config/providers/other_projects_provider.dart';
import 'package:odoo_auto_config/screens/odoo_workspace/git_action_dialog.dart';
import 'package:odoo_auto_config/screens/odoo_workspace/repo_branch_dialog.dart';
import 'package:odoo_auto_config/screens/odoo_workspace/repo_git_pull_dialog.dart';
import 'package:odoo_auto_config/screens/odoo_workspace/repo_info.dart';
import 'package:odoo_auto_config/screens/other_projects/other_projects_git_actions.dart';
import 'package:odoo_auto_config/screens/other_projects/simple_git_pull_dialog.dart';
import 'package:odoo_auto_config/screens/other_projects/simple_git_push_dialog.dart';
import 'package:odoo_auto_config/screens/other_projects/switch_branch_dialog.dart';
import 'package:odoo_auto_config/services/git_branch_service.dart';
import 'package:odoo_auto_config/widgets/git_error_text.dart';

import 'support/folders.dart';
import 'support/git_dialogs.dart';
import 'support/git_remote.dart';
import 'support/git_repo.dart';
import 'support/widget_io.dart';

String _switched(String actual, String expected) =>
    'Nothing was done: this repo is now on branch "$actual", not on '
    '"$expected". It may have been switched outside this app. Check the branch, '
    'then try again.';

RepoInfo _info(GitRepo repo, String name, String branch) =>
    RepoInfo(name: name, path: repo.root)..branch = branch;

/// Provider có sẵn trạng thái, không đọc config nào.
class _Projects extends OtherProjectsNotifier {
  _Projects(this.fixed);

  final OtherProjectsState fixed;

  @override
  Future<OtherProjectsState> build() async => fixed;
}

class _Host extends ConsumerStatefulWidget {
  const _Host(this.workspace);

  final WorkspaceInfo workspace;

  @override
  ConsumerState<_Host> createState() => _HostState();
}

class _HostState extends ConsumerState<_Host> with OtherProjectsGitActions {
  @override
  Widget build(BuildContext context) {
    ref.watch(otherProjectsProvider);
    return TextButton(
      onPressed: () => runGitPush(widget.workspace),
      child: const Text('push it'),
    );
  }
}

void main() {
  group('pull of a branch that is not checked out', () {
    <String, Widget Function(String path)>{
      'SimpleGitPullDialog': (path) => SimpleGitPullDialog(
          projectName: 'p', projectPath: path, targetBranch: 'dev'),
      'RepoGitPullDialog': (path) => RepoGitPullDialog(
          repoName: 'p', repoPath: path, targetBranch: 'dev'),
    }.forEach((name, dialog) {
      testWidgets('$name leaves unsaved work alone', (tester) async {
        await tester.runAsync(() async {
          final repo = await GitRemote.withBranches();
          repo.write('a', 'mine\n');
          final latest = await repo.commitOnRemote('dev', {'a': 'theirs\n'});
          final before = await repo.workState();
          await openGitDialog(tester, dialog(repo.root));
          expect(await repo.sha('dev'), latest);
          expect(await repo.workState(), before);
          expect(gitLog(tester).last, '[+] Done!');
        });
      });

      testWidgets('$name says so when it cannot', (tester) async {
        await tester.runAsync(() async {
          final repo = await GitRemote.withBranches();
          await repo.run(['branch', '-f', 'dev', 'work']);
          await repo.commitOnRemote('dev', {'b': '1\n'});
          await openGitDialog(tester, dialog(repo.root));
          expect(await repo.sha('dev'), await repo.sha('work'));
          expect(gitLog(tester), contains(contains('non-fast-forward')));
          expect(gitLog(tester).last, '[-] Script failed with exit code 1');
        });
      });
    });

    <String, Widget Function(String path)>{
      'SwitchBranchDialog': (path) => SwitchBranchDialog(
            projectPath: path,
            currentBranch: 'main',
            branchColor: (_) => Colors.blue,
            onSwitched: (_) {},
          ),
      'RepoBranchDialog': (path) => RepoBranchDialog(
            repoName: 'p',
            repoPath: path,
            currentBranch: 'main',
            branchColor: (_) => Colors.blue,
            onChanged: (_) {},
          ),
    }.forEach((name, dialog) {
      testWidgets('$name pulls the branch of the row', (tester) async {
        await tester.runAsync(() async {
          final repo = await GitRemote.withBranches();
          final latest = await repo.commitOnRemote('dev', {'b': '1\n'});
          await openGitDialog(tester, dialog(repo.root));
          await tester.tap(branchButton('dev', 'Pull dev'));
          await gitIdle(tester);
          expect(gitLog(tester).last, '[+] Done!');
          expect(await repo.sha('dev'), latest);
          expect(await repo.head(), 'refs/heads/main');
        });
      });
    });
  });

  group('SimpleGitPushDialog', () {
    Widget dialog(GitRepo repo, String branch) => SimpleGitPushDialog(
        projectName: 'p', projectPath: repo.root, currentBranch: branch);

    testWidgets('refuses another branch than the one on screen',
        (tester) async {
      await tester.runAsync(() async {
        final repo = await GitRemote.withBranches();
        await repo.commit({'b': '1\n'});
        final before = await repo.everything();
        await openGitDialog(tester, dialog(repo, 'work'));
        expect(await repo.everything(), before);
        expect(gitLog(tester).last, '[-] ${_switched('main', 'work')}');
        expect(gitLog(tester), isNot(contains(contains('Pushed!'))));
      });
    });

    for (final shown in ['main', '']) {
      testWidgets('pushes when the screen said "$shown"', (tester) async {
        await tester.runAsync(() async {
          final repo = await GitRemote.withBranches();
          await repo.commit({'b': '1\n'});
          await openGitDialog(tester, dialog(repo, shown));
          expect((await repo.remoteRefs())['refs/heads/main'],
              await repo.sha('main'));
          expect(gitLog(tester).last, contains('Pushed!'));
          expect(gitLog(tester), isNot(contains(startsWith('[-]'))));
        });
      });
    }

    testWidgets('does not rebase another branch after a rejected push',
        (tester) async {
      await tester.runAsync(() async {
        final repo = await GitRemote.withBranches();
        for (final branch in ['work', 'main']) {
          await repo.commitOnRemote(branch, {'b': '$branch\n'});
          await repo.run(['checkout', '-q', branch]);
          await repo.commit({'c': '$branch\n'});
        }
        await openGitDialog(tester, dialog(repo, 'main'));
        final button = find.text('Pull (rebase) & push');
        expect(button, findsOneWidget);
        await repo.run(['checkout', '-q', 'work']);
        final before = await repo.everything();
        await tester.tap(button);
        await gitIdle(tester);
        expect(await repo.everything(), before);
        expect(gitLog(tester).last, '[-] ${_switched('work', 'main')}');
      });
    });

    testWidgets('the push of a project card knows the branch on the card',
        (tester) async {
      await tester.runAsync(() async {
        bigScreen(tester);
        final repo = await GitRemote.withBranches();
        await repo.commit({'b': '1\n'});
        final before = await repo.everything();
        final workspace = WorkspaceInfo(
            name: 'p', path: repo.root, type: 'x', description: '', createdAt: '');
        await tester.pumpWidget(ProviderScope(
          overrides: [
            otherProjectsProvider.overrideWith(() => _Projects(
                OtherProjectsState(
                    workspaces: [workspace], branches: {repo.root: 'work'}))),
          ],
          child: gitApp(_Host(workspace)),
        ));
        await tester.pump();
        await tester.tap(find.text('push it'));
        await gitIdle(tester);
        expect(await repo.everything(), before);
        expect(gitLog(tester).last, '[-] ${_switched('main', 'work')}');
      });
    });
  });

  group('GitActionDialog', () {
    Future<List<String>> run(
        WidgetTester tester, String action, List<RepoInfo> repos,
        {String? branch, VoidCallback? onDone}) async {
      await openGitDialog(
          tester,
          GitActionDialog(
              title: 't',
              repos: repos,
              action: action,
              branch: branch,
              onDone: onDone ?? () {}));
      return gitLog(tester);
    }

    /// Repo có việc để [action] làm, và câu hỏi việc đó đã xong chưa.
    Future<(GitRepo, Future<bool> Function())> pending(String action) async {
      final repo = await GitRemote.withBranches();
      switch (action) {
        case 'pull':
          final latest = await repo.commitOnRemote('main', {'b': '1\n'});
          return (repo, () async => await repo.sha('main') == latest);
        case 'push':
          await repo.commit({'b': '1\n'});
        case 'publish':
          await repo.run(['checkout', '-q', '-b', 'new']);
        case 'switch':
          return (repo, () async => await repo.head() == 'refs/heads/dev');
      }
      final branch = await repo.head();
      return (
        repo,
        () async => (await repo.remoteRefs())[branch] == await repo.sha(branch)
      );
    }

    // Regression test cho bug B-M1: một repo hỏng làm dialog khóa mãi, và các repo sau
    // không được làm.
    for (final (action, command, file) in [
      ('pull', 'pull', false),
      ('push', 'push', true),
      ('switch', 'checkout', false),
      ('publish', 'push', true),
    ]) {
      final shown = action == 'publish' ? 'new' : 'main';

      testWidgets('$action: the first repo is gone, the others are done',
          (tester) async {
        await tester.runAsync(() async {
          final repos = [for (var i = 0; i < 3; i++) await pending(action)];
          takeAway(repos[0].$1.root, file: file);
          var done = 0;
          final log = await run(
              tester,
              action,
              [
                for (final (i, (repo, _)) in repos.indexed)
                  _info(repo, 'repo$i', shown),
              ],
              branch: 'dev',
              onDone: () => done++);
          expect(log.where((line) => line.startsWith('[-]')), [
            allOf(startsWith('[-] repo0: '), noFolder(file: file)),
          ]);
          expect(await repos[1].$2(), isTrue);
          expect(await repos[2].$2(), isTrue);
          expect(log.last, startsWith('[+] repo2: '));
          expect(done, 1);
          await closeGitDialog(tester);
        });
      });

      testWidgets('$action: the dialog goes away while git runs',
          (tester) async {
        await tester.runAsync(() async {
          final (gone, _) = await pending(action);
          takeAway(gone.root);
          final (repo, isDone) = await pending(action);
          final git = repo.hold(command);
          var done = 0;
          await startGitDialog(
              tester,
              GitActionDialog(
                  title: 't',
                  repos: [
                    _info(repo, 'repo', shown),
                    _info(gone, 'gone', shown),
                  ],
                  action: action,
                  branch: 'dev',
                  onDone: () => done++));
          await dropGitDialog(tester, git);
          expect(done, 1);
          expect(await isDone(), isTrue);
        });
      });
    }

    for (final (action, button) in [
      ('pull', 'Pull (rebase) (3)'),
      ('push', 'Pull (rebase) & push (3)'),
    ]) {
      testWidgets('rebase after $action: the first repo is gone, the others are '
          'done', (tester) async {
        await tester.runAsync(() async {
          final repos = [
            for (var i = 0; i < 3; i++) await GitRemote.withBranches(),
          ];
          for (final repo in repos) {
            await repo.run(['config', 'pull.ff', 'only']);
            await repo.commitOnRemote('main', {'b': '1\n'});
            await repo.commit({'c': '1\n'});
          }
          var done = 0;
          await run(
              tester,
              action,
              [
                for (final (i, repo) in repos.indexed)
                  _info(repo, 'repo$i', 'main'),
              ],
              onDone: () => done++);
          takeAway(repos[0].root);
          final before = gitLog(tester).length;
          await tester.tap(find.text(button));
          await gitIdle(tester);
          final log = gitLog(tester).skip(before);
          expect(log.where((line) => line.startsWith('[-]')),
              [allOf(startsWith('[-] repo0: '), noFolder())]);
          for (final repo in repos.skip(1)) {
            // Commit của mình giờ nằm trên commit của remote; push thì đưa nó lên.
            expect((await repo.remoteRefs())['refs/heads/main'],
                await repo.sha(action == 'push' ? 'main' : 'main~'));
          }
          expect(done, 2);
          await closeGitDialog(tester);
        });
      });
    }

    // Regression test cho bug m-7: màn hình nạp lại `RepoInfo` sau lần push bị từ chối.
    testWidgets('a reload does not change which branch may be rebased',
        (tester) async {
      await tester.runAsync(() async {
        final repo = await GitRemote.withBranches();
        for (final branch in ['work', 'main']) {
          await repo.commitOnRemote(branch, {'b': '$branch\n'});
          await repo.run(['checkout', '-q', branch]);
          await repo.commit({'c': '$branch\n'});
        }
        final info = _info(repo, 'r', 'main');
        await run(tester, 'push', [info]);
        await repo.run(['checkout', '-q', 'work']);
        info.branch = 'work';
        final before = await repo.everything();
        await tester.tap(find.text('Pull (rebase) & push (1)'));
        await gitIdle(tester);
        expect(await repo.everything(), before);
        expect(gitLog(tester).last, '[-] r: ${_switched('work', 'main')}');
      });
    });

    testWidgets('publish stays with the branch that was shown', (tester) async {
      await tester.runAsync(() async {
        final (first, isDone) = await pending('publish');
        // Chỉ `rememberPublished` làm git ở đây biết nhánh vừa push.
        await first.run([
          'config', 'remote.origin.fetch', //
          '+refs/heads/main:refs/remotes/origin/main',
        ]);
        final (second, secondIsDone) = await pending('publish');
        final infos = [
          _info(first, 'first', 'new'),
          _info(second, 'second', 'new'),
        ];
        final git = second.hold('push');
        await startGitDialog(
            tester,
            GitActionDialog(
                title: 't', repos: infos, action: 'publish', onDone: () {}));
        await pumpUntil(tester, 'push', () => git.reached);
        for (final info in infos) {
          info.branch = 'dev';
        }
        git.release();
        await gitIdle(tester);

        expect(gitLog(tester).where((line) => line.startsWith('[')), [
          '[>] Publishing first (new)...',
          '[+] first: published',
          '[>] Publishing second (new)...',
          '[+] second: published',
        ]);
        expect(await isDone(), isTrue);
        expect(await secondIsDone(), isTrue);
        expect((await first.refs())['refs/remotes/origin/new'],
            await first.sha('new'));
      });
    });

    testWidgets('push skips a repo that is on another branch', (tester) async {
      await tester.runAsync(() async {
        final wrong = await GitRemote.withBranches();
        await wrong.commit({'b': '1\n'});
        final before = await wrong.everything();
        final right = await GitRemote.withBranches();
        await right.commit({'b': '1\n'});
        final log = await run(tester, 'push', [
          _info(wrong, 'wrong', 'work'),
          _info(right, 'right', 'main'),
        ]);
        expect(await wrong.everything(), before);
        expect((await right.remoteRefs())['refs/heads/main'],
            await right.sha('main'));
        expect(log, contains('[-] wrong: ${_switched('main', 'work')}'));
        expect(log.last, '[+] right: pushed');
      });
    });

    testWidgets('push works while the branch is not known yet', (tester) async {
      await tester.runAsync(() async {
        final repo = await GitRemote.withBranches();
        await repo.commit({'b': '1\n'});
        final log = await run(tester, 'push', [_info(repo, 'r', '')]);
        expect(log.last, '[+] r: pushed');
      });
    });

    // Rebase viết lại commit của nhánh, nên cũng phải là nhánh trên màn hình.
    testWidgets('does not rebase another branch after a rejected push',
        (tester) async {
      await tester.runAsync(() async {
        final repo = await GitRemote.withBranches();
        for (final branch in ['work', 'main']) {
          await repo.commitOnRemote(branch, {'b': '$branch\n'});
          await repo.run(['checkout', '-q', branch]);
          await repo.commit({'c': '$branch\n'});
        }
        await run(tester, 'push', [_info(repo, 'r', 'main')]);
        await repo.run(['checkout', '-q', 'work']);
        final before = await repo.everything();
        await tester.tap(find.text('Pull (rebase) & push (1)'));
        await gitIdle(tester);
        expect(await repo.everything(), before);
        expect(gitLog(tester).last, '[-] r: ${_switched('work', 'main')}');
      });
    });

    testWidgets('publish pushes the branch, not the tag of its name',
        (tester) async {
      await tester.runAsync(() async {
        final repo = await GitRemote.withBranches();
        await repo.run(['checkout', '-q', '-b', 'new', 'dev']);
        await repo.strayTag('new');
        final log = await run(tester, 'publish', [_info(repo, 'r', 'new')]);
        expect(log.last, '[+] r: published');
        expect((await repo.remoteRefs())['refs/heads/new'],
            await repo.sha('refs/heads/new'));
      });
    });

    testWidgets('switch says what it did, and creates nothing when refused',
        (tester) async {
      await tester.runAsync(() async {
        final here = await GitRemote.withBranches();
        final nowhere = await GitRepo.create(committed: {'a': '1'});
        final refused = await GitRemote.withBranches();
        await refused.run(['branch', '-q', '-D', 'dev']);
        refused.write('dev.txt', 'mine\n');
        final before = await refused.everything();
        final log = await run(tester, 'switch', branch: 'dev', [
          _info(here, 'here', 'main'),
          _info(nowhere, 'nowhere', 'main'),
          _info(refused, 'refused', 'main'),
        ]);
        expect(log, contains('[+] here: Switched to dev'));
        expect(await here.head(), 'refs/heads/dev');
        expect(log, contains('[+] nowhere: Created and switched to dev'));
        expect(await nowhere.head(), 'refs/heads/dev');
        expect(log, contains(startsWith('[-] refused: failed — ')));
        expect(await refused.everything(), before);
      });
    });
  });

  test('gitErrorText says what is wrong in every language', () {
    const texts = {
      'en': (
        'Nothing was done: this repo is now on branch "now", not on "seen". It '
            'may have been switched outside this app. Check the branch, then try '
            'again.',
        'Nothing was done: this repo is not on any branch (detached HEAD). '
            'Switch to a branch first.',
        'A rebase, merge, cherry-pick or revert is already in progress in this '
            'repo. Finish or abort it in a terminal first.',
      ),
      'vi': (
        'Chưa làm gì cả: repo này đang ở nhánh "now", không phải "seen". Có thể '
            'nhánh đã được chuyển ở ngoài app. Hãy kiểm tra lại nhánh rồi thử lại.',
        'Chưa làm gì cả: repo này không ở nhánh nào (detached HEAD). Hãy chuyển '
            'sang một nhánh trước.',
        'Repo này đang có rebase, merge, cherry-pick hoặc revert dở. Hãy hoàn '
            'tất hoặc huỷ nó trong terminal trước.',
      ),
      'ko': (
        '아무 작업도 하지 않았습니다. 이 저장소는 현재 "seen" 브랜치가 아니라 "now" 브랜치에 '
            '있습니다. 앱 밖에서 전환되었을 수 있습니다. 브랜치를 확인한 후 다시 시도하세요.',
        '아무 작업도 하지 않았습니다. 이 저장소는 어떤 브랜치에도 있지 않습니다(detached HEAD). '
            '먼저 브랜치로 전환하세요.',
        '이 저장소에서 이미 rebase, merge, cherry-pick 또는 revert가 진행 중입니다. 먼저 '
            '터미널에서 완료하거나 취소하세요.',
      ),
    };
    texts.forEach((locale, expected) {
      final l10n = lookupAppLocalizations(Locale(locale));
      String text(HeadProblemKind kind) => gitErrorText(
          l10n, HeadProblem(kind, expected: 'seen', actual: 'now'));
      expect((
        text(HeadProblemKind.otherBranch),
        text(HeadProblemKind.detached),
        text(HeadProblemKind.busy),
      ), expected);
      expect(gitErrorText(l10n, const FormatException('x')),
          const FormatException('x').toString());
    });
  });
}
