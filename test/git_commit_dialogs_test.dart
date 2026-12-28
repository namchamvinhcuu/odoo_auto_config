// Bốn dialog commit trên repo git thật. Hai dialog có tick (Other Projects và Odoo
// Workspace): danh sách, commit và Discard phải đúng với mọi tên file, và chỉ push sau
// khi đã commit. Hai dialog commit nhiều repo. Kèm hộp xác nhận Discard.

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/constants/app_constants.dart';
import 'package:odoo_auto_config/l10n/app_localizations.dart';
import 'package:odoo_auto_config/screens/odoo_projects/git_commit_dialog.dart';
import 'package:odoo_auto_config/screens/odoo_workspace/repo_commit_dialog.dart';
import 'package:odoo_auto_config/screens/odoo_workspace/repo_info.dart';
import 'package:odoo_auto_config/screens/odoo_workspace/workspace_commit_dialog.dart';
import 'package:odoo_auto_config/screens/other_projects/simple_git_commit_dialog.dart';
import 'package:odoo_auto_config/services/git_service.dart';
import 'package:odoo_auto_config/services/git_status_parser.dart';
import 'package:odoo_auto_config/widgets/discard_confirm_dialog.dart';
import 'package:odoo_auto_config/widgets/log_output.dart';

import 'support/folders.dart';
import 'support/git_dialogs.dart';
import 'support/git_remote.dart';
import 'support/git_repo.dart';
import 'support/widget_io.dart';

final _long = 'some text\n' * 8;

Widget _app(Widget home, {String locale = 'en'}) => MaterialApp(
      locale: Locale(locale),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(body: home),
    );

/// Mở [dialog] như app mở nó, và chờ danh sách.
Future<void> _open(WidgetTester tester, Widget dialog) async {
  tester.view.physicalSize = const Size(1800, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(_app(Builder(
    builder: (context) => TextButton(
      onPressed: () =>
          AppDialog.show<void>(context: context, builder: (_) => dialog),
      child: const Text('open'),
    ),
  )));
  await tester.tap(find.text('open'));
  await tester.pump();
  await _idle(tester);
}

Future<void> _idle(WidgetTester tester) => pumpUntil(tester, 'git xong',
    () => find.byType(LinearProgressIndicator).evaluate().isEmpty);

/// Các dòng của danh sách, đúng như người dùng đọc, kể cả dòng phải cuộn mới thấy.
List<String> _rows(WidgetTester tester) {
  final list = find.ancestor(
      of: find.byType(CheckboxListTile).first, matching: find.byType(ListView));
  final rows = tester.widget<ListView>(list).childrenDelegate
      as SliverChildBuilderDelegate;
  return [
    for (var i = 0; i < rows.childCount!; i++)
      _text(rows.builder(tester.element(list), i)! as CheckboxListTile),
  ];
}

String _text(CheckboxListTile row) =>
    (row.title! as Text).textSpan!.toPlainText();

/// Log không có mã màu.
List<String> _log(WidgetTester tester) => [
      for (final log in tester.widgetList<LogOutput>(find.byType(LogOutput)))
        for (final line in log.lines)
          line.replaceAll(RegExp('\x1B\\[[0-9;]*m'), ''),
    ];

/// Lần push cuối đã xong.
void _expectPushed(WidgetTester tester) {
  final log = _log(tester);
  final start = log.lastIndexOf('> git push');
  expect(start, isNot(-1), reason: log.join('\n'));
  expect(log.last, '[+] Push done');
  expect(log.sublist(start), isNot(contains(startsWith('[-]'))));
}

/// Dialog đóng được, tức là nó không còn khóa.
bool _canClose(WidgetTester tester) =>
    tester
        .widget<IconButton>(find.widgetWithIcon(IconButton, Icons.close))
        .onPressed !=
    null;

/// Không commit thêm lần nữa được.
bool _doneCommitting(WidgetTester tester) => tester
    .widgetList<FilledButton>(find.byType(FilledButton))
    .every((button) => button.onPressed == null);

/// Repo ở [dir] biến mất sau khi app đã commit: ngay sau `git commit`, hoặc sau lần đọc
/// lại trạng thái, tức là ngay trước khi push.
void _loseAfterCommit(GitRepo repo, String dir, {String after = 'status'}) {
  final committed = '${repo.temp}/committed';
  repo.beforeGit('''
[ "\$1" != commit ] || : > '$committed'
[ "\$1" != '$after' ] || [ ! -e '$committed' ] || {
  '${repo.git}' "\$@"; mv '$dir' '$dir.away'; exit 0
}''');
}

/// Dòng cho một repo mà lần bấm trước đã làm xong.
String _alreadyDone(String name) => '[!] $name: already done in this window. To commit '
    'newer changes, open this dialog again.';

Future<void> _untick(WidgetTester tester, String row) async {
  await tester.tap(find.byWidgetPredicate((w) =>
      w is CheckboxListTile && _text(w) == row));
  await tester.pump();
}

/// Commit phần đang chọn, không push trừ khi [push].
Future<void> _commit(WidgetTester tester, {bool push = false}) async {
  if (!push) await tester.tap(find.text('Push after commit'));
  await tester.enterText(find.byType(TextField), 'message');
  await tester.pump();
  await tester.tap(find.widgetWithIcon(FilledButton, Icons.check));
  await tester.pump();
  await _idle(tester);
}

/// Nối repo ở [dir] với một remote mới, đã có commit hiện tại. Trả về hàm đọc commit
/// của remote.
Future<Future<String> Function()> _remote(GitRepo repo, String dir) async {
  final remote = '$dir.remote';
  await repo.run(['init', '-q', '--bare', remote]);
  await repo.run(['remote', 'add', 'origin', remote], dir: dir);
  await repo.run(['push', '-q', '-u', 'origin', 'main'], dir: dir);
  return () => repo.run(['rev-parse', 'main'], dir: remote);
}

/// Repo ở [dir] dừng giữa một merge, file `a` có dấu xung đột.
Future<void> _conflict(GitRepo repo, String dir) async {
  await repo.run(['checkout', '-q', '-b', 'other'], dir: dir);
  await repo.commit({'a': 'theirs\n'}, dir: dir);
  await repo.run(['checkout', '-q', 'main'], dir: dir);
  await repo.commit({'a': 'ours\n'}, dir: dir);
  await repo.run(['push', '-q'], dir: dir);
  await repo.run(['merge', 'other'], dir: dir, fails: true);
}

const _conflictLine =
    '[-] Nothing committed, these files still have a conflict: a. Resolve it and '
    'tick them, or run git add on them in a terminal.';

void main() {
  final dialogs = <String, Widget Function(String path)>{
    'SimpleGitCommitDialog': (path) =>
        SimpleGitCommitDialog(projectName: 'p', projectPath: path),
    'RepoCommitDialog': (path) =>
        RepoCommitDialog(repoName: 'p', repoPath: path),
  };

  dialogs.forEach((name, dialog) {
    group(name, () {
      testWidgets('commits any file name, a deletion and a rename',
          (tester) async {
        await tester.runAsync(() async {
          final repo = await GitRepo.create(committed: {
            'my file.txt': 'v1', 'app/[x]': 'v1', 'app/x': 'v1', //
            'gone': 'v1', 'staged gone': 'v1', 'cũ.txt': _long,
          });
          fill(repo.root, {
            'my file.txt': 'v2', 'app/[x]': 'v2', 'app/x': 'v2', //
            'tài liệu.txt': 'v2',
          });
          repo.delete('gone');
          await repo.run(['rm', '-q', 'staged gone']);
          await repo.run(['mv', 'cũ.txt', 'mới.txt']);

          // Project là một thư mục con của repo.
          await _open(tester, dialog(repo.path('app')));
          expect(
              _rows(tester),
              unorderedEquals([
                'M  my file.txt', 'M  app/[x]', 'M  app/x', 'D  gone', //
                'D  staged gone', 'R  cũ.txt → mới.txt', '??  tài liệu.txt',
              ]));
          await _untick(tester, 'M  app/x');
          await _commit(tester);

          expect(_log(tester), contains(startsWith('[+]')));
          expect(_log(tester), isNot(contains(startsWith('[-]'))));
          final committed = await repo.run([
            '-c', 'core.quotePath=false', 'show', '--name-status', //
            '--format=%s', 'HEAD',
          ]);
          expect(
              committed.trim().split('\n').where((l) => l.isNotEmpty),
              unorderedEquals([
                'message', 'M\tmy file.txt', 'M\tapp/[x]', 'D\tgone', //
                'D\tstaged gone', 'R100\tcũ.txt\tmới.txt', 'A\ttài liệu.txt',
              ]));
          expect(await repo.status(), [' M app/x']);
        });
      });

      testWidgets('commits names that mean something to a shell',
          (tester) async {
        await tester.runAsync(() async {
          const names = [
            'R&D.txt', 'a^b', '100%.txt', 'a;b', r'$HOME', '`x`', "it's", //
          ];
          final repo = await GitRepo.create(committed: {'a': 'a'});
          fill(repo.root, {for (final n in names) n: 'x'});
          await _open(tester, dialog(repo.root));
          await _commit(tester);
          expect(_log(tester), isNot(contains(startsWith('[-]'))));
          final committed = await repo.run(
              ['show', '--name-only', '--format=', '-z', 'HEAD']);
          expect(committed.split('\x00').where((n) => n.isNotEmpty),
              unorderedEquals(names));
          expect(await repo.status(), isEmpty);
        });
      });

      testWidgets('discards after the confirmation and logs each result',
          (tester) async {
        await tester.runAsync(() async {
          final repo = await GitRepo.create(committed: {
            '.gitignore': '*.log\n', 'a b': 'v1', 'keep': 'v1', 'cũ': _long, //
            'app/z': 'z',
          });
          fill(repo.root, {
            'a b': 'v2', 'keep': 'v2', 'new': 'x', 'dir/f': 'x', //
            'dir/x.log': 'x', 'repo/.git/HEAD': 'x', 'repo/f': 'x',
          });
          await repo.run(['mv', 'cũ', 'mới']);

          await _open(tester, dialog(repo.path('app')));
          await _untick(tester, 'M  keep');
          await tester.tap(find.widgetWithText(TextButton, 'Discard Selected'));
          await pumpUntil(tester, 'hộp xác nhận',
              () => find.byType(DiscardConfirmDialog).evaluate().isNotEmpty);
          expect(repo.files(), containsPair('a b', 'v2'));
          await tester.tap(find.widgetWithText(FilledButton, 'Discard'));
          await tester.pump();
          await _idle(tester);

          expect(_log(tester).first, '> git discard (5 files)');
          expect(_log(tester).skip(1), unorderedEquals([
            '[+] restored: a b',
            '[+] restored: cũ',
            '[+] deleted: new',
            '[+] deleted: mới',
            '[+] deleted: dir/ (ignored files stay)',
            '[-] repo/: not deleted, there is a git repository in it: '
                '${repo.path('repo')}',
          ]));
          expect(repo.files(), {
            '.gitignore': '*.log\n', 'a b': 'v1', 'keep': 'v2', 'cũ': _long, //
            'dir': '<folder>', 'dir/x.log': 'x', 'repo': '<folder>',
            'repo/.git': '<folder>', 'repo/.git/HEAD': 'x', 'repo/f': 'x',
            'app': '<folder>', 'app/z': 'z',
          });
          expect(_rows(tester), unorderedEquals(['M  keep', '??  repo/']));
        });
      });

      testWidgets('closing the confirmation discards nothing', (tester) async {
        await tester.runAsync(() async {
          final repo = await GitRepo.create(committed: {'a': 'v1'});
          fill(repo.root, {'a': 'v2', 'new': 'x'});
          await _open(tester, dialog(repo.root));
          await tester.tap(find.widgetWithText(TextButton, 'Discard Selected'));
          await pumpUntil(tester, 'hộp xác nhận',
              () => find.byType(DiscardConfirmDialog).evaluate().isNotEmpty);
          await tester.tap(find.descendant(
              of: find.byType(DiscardConfirmDialog),
              matching: find.byIcon(Icons.close)));
          await pumpUntil(tester, 'hộp xác nhận đóng',
              () => find.byType(DiscardConfirmDialog).evaluate().isEmpty);
          await _idle(tester);
          expect(repo.files(), {'a': 'v2', 'new': 'x'});
          expect(_log(tester), isEmpty);
        });
      });

      testWidgets('shows why git cannot list the changes', (tester) async {
        await tester.runAsync(() async {
          final repo = await GitRepo.create();
          await _open(tester, dialog(repo.temp));
          expect(_log(tester).single,
              allOf(startsWith('[-] '), contains('not a git repository')));
          expect(find.text('No changes to commit'), findsNothing);
        });
      });

      testWidgets('a ticked file that vanished stops the commit',
          (tester) async {
        await tester.runAsync(() async {
          final repo = await GitRepo.create(committed: {'a': 'v1'});
          fill(repo.root, {'a': 'v2', 'vanished': 'x'});
          await _open(tester, dialog(repo.root));
          repo.delete('vanished');
          await _commit(tester);
          expect(
              _log(tester).last,
              '[-] Nothing committed, these files have changed since the list '
              'was read: vanished. Refresh the list.');
          expect(await repo.run(['rev-list', '--count', 'HEAD']), '1\n');
          expect(await repo.status(), [' M a']);
        });
      });

      testWidgets('an unticked file that was staged is not pushed',
          (tester) async {
        await tester.runAsync(() async {
          final repo = await GitRepo.create(committed: {'a': 'v1'});
          final pushed = await _remote(repo, repo.root);
          fill(repo.root, {'a': 'v2', 'secret.env': 'x'});
          await repo.run(['add', 'secret.env']);
          await _open(tester, dialog(repo.root));
          await _untick(tester, 'A  secret.env');
          await _commit(tester, push: true);

          expect(await pushed(), await repo.run(['rev-parse', 'HEAD']));
          expect(await repo.run(['show', '--name-only', '--format=', 'HEAD']),
              'a\n');
          expect(await repo.status(), ['A  secret.env']);
          expect(_log(tester).first, '> git commit -m "message" (1 files)');
          expect(_log(tester),
              containsAllInOrder(['[+] Committed successfully!', '[+] Push done']));
        });
      });

      testWidgets('a conflict: nothing is pushed, and it can be corrected',
          (tester) async {
        await tester.runAsync(() async {
          final repo = await GitRepo.create(committed: {'a': 'base\n'});
          final pushed = await _remote(repo, repo.root);
          await _conflict(repo, repo.root);
          final before = await pushed();
          await _open(tester, dialog(repo.root));
          await _commit(tester, push: true);

          expect(await pushed(), before);
          expect(_log(tester),
              ['> git commit -m "message" (1 files)', _conflictLine]);
          expect(await repo.status(), ['UU a']);

          repo.write('a', 'both\n');
          await _commit(tester, push: true);
          _expectPushed(tester);
          expect(await pushed(), await repo.run(['rev-parse', 'HEAD']));
          expect(await repo.run(['show', 'HEAD:a']), 'both\n');
        });
      });

      testWidgets('a hook that refuses: its output is shown, nothing is pushed',
          (tester) async {
        await tester.runAsync(() async {
          final repo = await GitRepo.create(committed: {'a': 'v1'});
          final pushed = await _remote(repo, repo.root);
          final before = await pushed();
          repo.write('a', 'v2');
          final hook = writeScript(
              repo.path('.git/hooks/pre-commit'), 'echo "bad style" >&2; exit 1');
          await _open(tester, dialog(repo.root));
          await _commit(tester, push: true);
          expect(_log(tester).skip(1),
              ['bad style', '[-] Commit failed with exit code 1']);
          expect(await pushed(), before);

          writeScript(hook, 'exit 0');
          await _commit(tester, push: true);
          _expectPushed(tester);
          expect(await pushed(), isNot(before));
        });
      });

      testWidgets('a git repo inside is left out, and the log says so',
          (tester) async {
        await tester.runAsync(() async {
          final repo = await GitRepo.create(committed: {'a': 'v1'});
          fill(repo.root, {'a': 'v2', 'clone/f': 'x'});
          await repo.run(['init', '-q', 'clone']);
          const line =
              '[!] clone/ is left out, there is another git repository in it.';
          await _open(tester, dialog(repo.root));
          await _untick(tester, 'M  a');
          await _commit(tester);
          expect(_log(tester).skip(1), [line, '[-] No changes to commit']);

          await _untick(tester, 'M  a'); // tick lại
          await tester.tap(find.widgetWithIcon(FilledButton, Icons.check));
          await tester.pump();
          await _idle(tester);
          expect(_log(tester),
              containsAllInOrder([line, '[+] Committed successfully!']));
          expect(await repo.run(['show', '--name-only', '--format=', 'HEAD']),
              'a\n');
        });
      });

      testWidgets('names the ticked files that still have changes',
          (tester) async {
        await tester.runAsync(() async {
          final repo = await GitRepo.create(committed: {'a': 'v1', 'k': 'v1'});
          repo.write('sub/f', 'f');
          await repo.run(['init', '-q', 'sub']);
          await repo.commit({}, dir: repo.path('sub'));
          await repo.commit({});
          repo.delete('k');
          fill(repo.root, {'a': 'v2', 'sub/f': 'v2', 'k/f': 'folder now'});
          await _open(tester, dialog(repo.root));
          await _commit(tester);
          expect(_log(tester), contains('[+] Committed successfully!'));
          final left = _log(tester)
              .where((line) => line.contains('Not in this commit: '))
              .join('\n');
          expect(left, allOf(contains('sub'), contains(RegExp(r'\bk\b'))));
          expect(await repo.status(), unorderedEquals([' M sub', '?? k/']));
        });
      });

      testWidgets('says nothing about files that are not ticked',
          (tester) async {
        await tester.runAsync(() async {
          final repo = await GitRepo.create(committed: {'a': 'v1', 'b': 'v1'});
          fill(repo.root, {'a': 'v2', 'b': 'v2', 'n': 'n'});
          await repo.run(['add', 'b']);
          await _open(tester, dialog(repo.root));
          await _untick(tester, 'M  b');
          await _untick(tester, '??  n');
          await _commit(tester);
          expect(_log(tester).last, '[+] Committed successfully!');
          expect(_log(tester), isNot(contains(contains('Not in this commit'))));
        });
      });

      // Regression test cho bug B-M1: sau một lỗi, dialog coi như đã commit.
      for (final push in [false, true]) {
        testWidgets('the folder is gone: it can be tried again (push: $push)',
            (tester) async {
          await tester.runAsync(() async {
            final repo = await GitRepo.create(committed: {'a': 'v1'});
            final pushed = await _remote(repo, repo.root);
            final before = await pushed();
            repo.write('a', 'v2');
            await _open(tester, dialog(repo.root));
            final back = takeAway(repo.root, file: push);
            await _commit(tester, push: push);
            expect(_log(tester).last,
                allOf(startsWith('[-] '), noFolder(file: push)));
            expect(_canClose(tester), isTrue);
            expect(
                tester.widget<TextField>(find.byType(TextField)).enabled, isTrue);

            back();
            await tester.tap(find.widgetWithIcon(FilledButton, Icons.check));
            await tester.pump();
            await _idle(tester);
            expect(_doneCommitting(tester), isTrue);
            final now = await repo.run(['rev-parse', 'HEAD']);
            expect(now, isNot(before));
            expect(await pushed(), push ? now : before);
          });
        });
      }

      for (final (what, reason) in [
        ('fails', contains('Push failed')),
        ('cannot start', noFolder()),
      ]) {
        testWidgets('a push that $what: the commit is done', (tester) async {
          await tester.runAsync(() async {
            final repo = await GitRepo.create(committed: {'a': 'v1'});
            await _remote(repo, repo.root);
            repo.write('a', 'v2');
            await _open(tester, dialog(repo.root));
            what == 'fails'
                ? takeAway('${repo.root}.remote')
                : _loseAfterCommit(repo, repo.root);
            await _commit(tester, push: true);
            expect(_log(tester), contains('[+] Committed successfully!'));
            expect(_log(tester).last, allOf(startsWith('[-] '), reason));
            expect(_doneCommitting(tester), isTrue);
            expect(_canClose(tester), isTrue);
          });
        });
      }

      for (final gone in [false, true]) {
        testWidgets('the dialog goes away while git runs (folder gone: $gone)',
            (tester) async {
          await tester.runAsync(() async {
            final repo = await GitRepo.create(committed: {'a': 'v1'});
            final pushed = await _remote(repo, repo.root);
            repo.write('a', 'v2');
            await _open(tester, dialog(repo.root));
            await tester.enterText(find.byType(TextField), 'message');
            await tester.pump();
            final git = repo.hold(gone ? 'symbolic-ref' : 'push');
            await tester.tap(find.widgetWithIcon(FilledButton, Icons.check));
            await dropGitDialog(tester, git,
                meanwhile: gone ? () => takeAway(repo.root) : null);
            if (!gone) {
              expect(await pushed(), await repo.run(['rev-parse', 'HEAD']));
            }
          });
        });
      }
    });
  });

  /// Hai dialog commit mọi repo trong `<project>/addons`.
  final batch = <String,
      Widget Function(String project, List<String> names, VoidCallback onDone)>{
    'GitCommitDialog': (project, names, onDone) =>
        GitCommitDialog(projectName: 'p', projectPath: project),
    'WorkspaceCommitDialog': (project, names, onDone) => WorkspaceCommitDialog(
        repos: [
          for (final name in names)
            RepoInfo(name: name, path: '$project/addons/$name'),
        ],
        onDone: onDone),
  };

  batch.forEach((name, dialog) {
    group(name, () {
      /// Số lần dialog báo cho màn hình đã mở nó.
      var done = 0;
      setUp(() => done = 0);

      Future<void> open(
          WidgetTester tester, String project, List<String> names) async {
        await _open(tester, dialog(project, names, () => done++));
        await tester.enterText(find.byType(TextField), 'message');
        await tester.pump();
      }

      /// Commit và push, chờ tới khi dialog mở khóa.
      Future<void> commit(WidgetTester tester) async {
        await tester.tap(find.byType(FilledButton));
        await tester.pump();
        await pumpUntil(tester, 'dialog mở khóa', () => _canClose(tester));
      }

      Future<void> run(
          WidgetTester tester, String project, List<String> names) async {
        await open(tester, project, names);
        await commit(tester);
      }

      /// Các repo trong `<temp>/project/addons`, mỗi repo có một remote. Trả về hàm
      /// đọc commit của từng remote.
      Future<Map<String, Future<String> Function()>> addons(
              GitRepo repo, List<String> names) async =>
          {
            for (final name in names)
              name: await () async {
                final dir = '${repo.temp}/project/addons/$name';
                fill(dir, {'a': 'base\n', 'dir/x': 'x'});
                await repo.run(['init', '-q'], dir: dir);
                await repo.commit({}, dir: dir);
                return _remote(repo, dir);
              }(),
          };

      testWidgets('goes on with the next repo after one that is refused',
          (tester) async {
        await tester.runAsync(() async {
          final repo = await GitRepo.create();
          const names = ['1 conflict', '2 clone', '3 hook', '4 good'];
          final pushed = await addons(repo, names);
          final project = '${repo.temp}/project';
          final [conflict, clone, hook, good] = [
            for (final name in names) '$project/addons/$name',
          ];
          await _conflict(repo, conflict);
          fill(clone, {'clone/f': 'x'});
          await repo.run(['init', '-q', 'clone'], dir: clone);
          fill(hook, {'a': 'v2'});
          writeScript('$hook/.git/hooks/pre-commit', 'echo "bad style"; exit 1');
          fill(good, {'a': 'v2', 'n': 'n', 'staged': 's'});
          await repo.run(['add', 'staged'], dir: good);
          final before = {
            for (final MapEntry(:key, :value) in pushed.entries)
              key: await value(),
          };

          await run(tester, project, names);

          expect(tester.takeException(), isNull);
          expect(find.byType(LogOutput), findsOneWidget);
          final log = _log(tester);
          int line(String text) {
            final at = log.indexWhere((l) => l.contains(text));
            expect(at, isNot(-1), reason: '$text\n${log.join('\n')}');
            return at;
          }

          final [first, second, third, last] = [for (final n in names) line(n)];
          expect(log.sublist(first + 1, second), [_conflictLine]);
          expect(log.sublist(second + 1, third), [
            '[!] clone/ is left out, there is another git repository in it.',
            '[-] No changes to commit',
          ]);
          expect(log.sublist(third + 1, last),
              ['bad style', '[-] Commit failed with exit code 1']);
          expect(log.sublist(last), contains('[+] Committed successfully!'));
          expect(log.where((l) => l.startsWith('[+]')),
              hasLength(2), reason: log.join('\n'));

          for (final name in names.take(3)) {
            expect(await pushed[name]!(), before[name], reason: name);
          }
          expect(await pushed['4 good']!(),
              await repo.run(['rev-parse', 'HEAD'], dir: good));
          expect(
              await repo.run(['show', '--name-only', '--format=', 'HEAD'],
                  dir: good),
              'a\nn\nstaged\n');
          expect(await repo.run(['show', 'HEAD:a'], dir: conflict), 'ours\n');
          expect(await repo.run(['status', '--porcelain'], dir: conflict),
              'UU a\n');
          // Hai repo bị từ chối, nên chưa xong. Lần sau chỉ commit hai repo đó.
          expect(_doneCommitting(tester), isFalse);
          final message = tester.widget<TextField>(find.byType(TextField));
          expect(message.enabled, isTrue);
          expect(message.controller!.text, 'message');
          fill(conflict, {'a': 'both\n'});
          File('$hook/.git/hooks/pre-commit').deleteSync();
          fill(good, {'a': 'half done'});
          final goodCommit = await pushed['4 good']!();

          await commit(tester);
          for (final (name, dir) in [('1 conflict', conflict), ('3 hook', hook)]) {
            final head = await repo.run(['rev-parse', 'HEAD'], dir: dir);
            expect(await pushed[name]!(), head, reason: name);
            expect(head, isNot(before[name]), reason: name);
          }
          expect(await pushed['4 good']!(), goodCommit);
          expect(await repo.run(['rev-parse', 'HEAD'], dir: good), goodCommit);

          // Xong thì không commit lại được, và đóng được.
          expect(_doneCommitting(tester), isTrue);
          await tester.tap(find.byIcon(Icons.close));
          await pumpUntil(tester, 'dialog đóng',
              () => find.byType(AlertDialog).evaluate().isEmpty);
        });
      });

      testWidgets('commits all of a file that became a folder, and a tracked '
          'file in an ignored folder', (tester) async {
        await tester.runAsync(() async {
          final repo = await GitRepo.create();
          await addons(repo, ['r']);
          final dir = '${repo.temp}/project/addons/r';
          await repo.commit({'.gitignore': 'dir/\n'}, dir: dir);
          File('$dir/a').deleteSync();
          fill(dir, {'dir/x': 'x2', 'a/f': 'folder now'});

          await run(tester, '${repo.temp}/project', ['r']);

          expect(_log(tester), contains('[+] Committed successfully!'));
          expect(
              await repo.run(
                  ['show', '--no-renames', '--name-status', '--format=', 'HEAD'],
                  dir: dir),
              'D\ta\nA\ta/f\nM\tdir/x\n');
          expect(await repo.run(['status', '--porcelain'], dir: dir), '');
        });
      });

      // Regression test cho bug B-M1: một repo hỏng làm dialog khóa mãi, và các repo
      // sau không được commit.
      for (final (what, file) in [('removed', false), ('a file now', true)]) {
        testWidgets('the first folder is $what: the others are done, and it can '
            'be tried again', (tester) async {
          await tester.runAsync(() async {
            final repo = await GitRepo.create();
            const names = ['1 gone', '2 good', '3 good'];
            final pushed = await addons(repo, names);
            final project = '${repo.temp}/project';
            String dir(String name) => '$project/addons/$name';
            Future<void> expectOneCommit(String name) async {
              expect(
                  await repo
                      .run(['rev-list', '--count', 'HEAD'], dir: dir(name)),
                  '2\n',
                  reason: name);
              expect(await pushed[name]!(),
                  await repo.run(['rev-parse', 'HEAD'], dir: dir(name)),
                  reason: name);
            }

            for (final name in names) {
              fill(dir(name), {'a': 'v2'});
            }
            // Hook này để lại một thay đổi sau commit.
            writeScript('${dir('3 good')}/.git/hooks/pre-commit', 'echo x >> a');
            await open(tester, project, names);
            final back = takeAway(dir('1 gone'), file: file);
            await commit(tester);
            final log = _log(tester);
            expect(log.where((line) => line.startsWith('[-]')), [
              allOf(startsWith('[-] 1 gone: '), noFolder(file: file)),
            ]);
            expect(log, isNot(contains(contains('already done'))));
            await expectOneCommit('2 good');
            await expectOneCommit('3 good');
            expect(done, name == 'WorkspaceCommitDialog' ? 1 : 0);
            expect(
                tester.widget<TextField>(find.byType(TextField)).enabled, isTrue);

            back();
            fill(dir('2 good'), {'a': 'half done'});
            await commit(tester);
            for (final name in names) {
              await expectOneCommit(name);
            }
            expect(File('${dir('2 good')}/a').readAsStringSync(), 'half done');
            expect(
                _log(tester)
                    .skip(log.length)
                    .where((line) => line.contains(RegExp('[23] good'))),
                [_alreadyDone('2 good'), _alreadyDone('3 good')]);
            expect(_doneCommitting(tester), isTrue);
          });
        });
      }

      // `after` = lệnh git cuối cùng còn thấy thư mục. Sau `commit`, app còn đọc lại trạng
      // thái trước khi push, và chính lần đọc đó hỏng.
      for (final after in ['status', 'commit']) {
        for (final edited in [false, true]) {
          testWidgets(
              'committed, but the folder is gone after git $after: the next try '
              'only pushes (new edit: $edited)', (tester) async {
            await tester.runAsync(() async {
              final repo = await GitRepo.create();
              final pushed = await addons(repo, ['r']);
              final dir = '${repo.temp}/project/addons/r';
              fill(dir, {'a': 'v2'});
              await open(tester, '${repo.temp}/project', ['r']);
              _loseAfterCommit(repo, dir, after: after);
              await commit(tester);
              expect(_log(tester).last,
                  allOf(startsWith('[-] r: '), noFolder()));
              expect(
                  _log(tester),
                  containsAllInOrder([
                    if (after == 'commit')
                      allOf(startsWith('ProcessException'), noFolder()),
                    '[+] Committed successfully!',
                  ]));

              GitService.debugOverrideCachedGitPath(repo.git);
              Directory('$dir.away').renameSync(dir);
              if (edited) fill(dir, {'a': 'half done'});
              await commit(tester);
              expect(await repo.run(['rev-list', '--count', 'HEAD'], dir: dir),
                  '2\n');
              expect(await pushed['r']!(),
                  await repo.run(['rev-parse', 'HEAD'], dir: dir));
              expect(_doneCommitting(tester), isTrue);
            });
          });
        }
      }

      testWidgets('status fails right after the commit: the log says why, and '
          'the commit is pushed', (tester) async {
        await tester.runAsync(() async {
          final repo = await GitRepo.create();
          final pushed = await addons(repo, ['r']);
          final dir = '${repo.temp}/project/addons/r';
          fill(dir, {'a': 'v2'});
          await open(tester, '${repo.temp}/project', ['r']);
          final committed = '${repo.temp}/committed';
          repo.beforeGit('''
[ "\$1" != commit ] || : > '$committed'
[ "\$1" != status ] || [ ! -e '$committed' ] || {
  echo 'fatal: status is broken' >&2; exit 128
}''');
          await commit(tester);
          expect(_log(tester), contains(contains('fatal: status is broken')));
          expect(_log(tester), contains('[+] Committed successfully!'));
          expect(await repo.run(['rev-list', '--count', 'HEAD'], dir: dir),
              '2\n');
          expect(await pushed['r']!(),
              await repo.run(['rev-parse', 'HEAD'], dir: dir));
          expect(_doneCommitting(tester), isTrue);
        });
      });

      // Bấm Commit lần hai sau khi `1 gone` hỏng: các repo khác được sửa thêm ở giữa,
      // và chỗ sửa đó không được vào commit nào.
      group('the second try', () {
        late GitRepo repo;
        late Map<String, Future<String> Function()> pushed;
        late void Function() back;

        String dir(String name) => '${repo.temp}/project/addons/$name';

        Future<String> head(String name) =>
            repo.run(['rev-parse', 'HEAD'], dir: dir(name));

        /// `1 gone` và [others] có thay đổi, dialog đang mở, `1 gone` vừa mất.
        Future<void> start(WidgetTester tester, List<String> others) async {
          repo = await GitRepo.create();
          final names = ['1 gone', ...others];
          pushed = await addons(repo, names);
          for (final name in names) {
            fill(dir(name), {'a': 'v2'});
          }
          await open(tester, '${repo.temp}/project', names);
          back = takeAway(dir('1 gone'));
        }

        Future<void> togglePush(WidgetTester tester) async {
          await tester.tap(find.byType(Checkbox).last);
          await tester.pump();
        }

        /// Sửa [others], bấm lại. Trả về các dòng `[*]` (commit), `[>]` (push) và
        /// `[!]` mới. Lần bấm đầu không báo repo nào đã xong.
        Future<List<String>> again(
            WidgetTester tester, List<String> others) async {
          expect(_log(tester), isNot(contains(contains('already done'))));
          final before = _log(tester).length;
          back();
          for (final name in others) {
            fill(dir(name), {'a': 'half done'});
          }
          final commits = {for (final name in others) name: await head(name)};
          await commit(tester);
          for (final name in others) {
            expect(await head(name), commits[name], reason: name);
            expect(File('${dir(name)}/a').readAsStringSync(), 'half done');
          }
          expect(await repo.run(['rev-list', '--count', 'HEAD'],
              dir: dir('1 gone')), '2\n');
          expect(_doneCommitting(tester), isTrue);
          return _log(tester)
              .skip(before)
              .where((line) => line.startsWith(RegExp(r'\[[*>!]\]')))
              .toList();
        }

        testWidgets('pushes a repo again whose push was rejected',
            (tester) async {
          await tester.runAsync(() async {
            const others = ['2 rejected', '3 good'];
            await start(tester, others);
            final remote = takeAway('${dir('2 rejected')}.remote');
            await commit(tester);
            expect(_log(tester), contains('[-] Push failed for 2 rejected'));
            expect(_doneCommitting(tester), isFalse);

            remote();
            expect(await pushed['2 rejected']!(), isNot(await head('2 rejected')));
            expect(await again(tester, others), [
              allOf(startsWith('[*]'), contains('1 gone')),
              '[>] Pushing 1 gone...',
              _alreadyDone('2 rejected'),
              '[>] Pushing 2 rejected...',
              _alreadyDone('3 good'),
            ]);
            for (final name in ['1 gone', ...others]) {
              expect(await pushed[name]!(), await head(name), reason: name);
            }
          });
        });

        testWidgets('leaves a repo alone that had nothing to commit',
            (tester) async {
          await tester.runAsync(() async {
            await start(tester, ['2 nothing']);
            fill(dir('2 nothing'), {'a': 'base\n'});
            final before = await head('2 nothing');
            await commit(tester);
            expect(_log(tester).last, '[-] No changes to commit');
            expect(_doneCommitting(tester), isFalse);
            expect(await again(tester, ['2 nothing']), [
              allOf(startsWith('[*]'), contains('1 gone')),
              '[>] Pushing 1 gone...',
              _alreadyDone('2 nothing'),
            ]);
            expect(await pushed['2 nothing']!(), before);
          });
        });

        for (final ticked in [false, true]) {
          testWidgets('after a commit without push (box ticked now: $ticked)',
              (tester) async {
            await tester.runAsync(() async {
              await start(tester, ['2 good']);
              final before = await pushed['2 good']!();
              await togglePush(tester);
              await commit(tester);
              expect(await head('2 good'), isNot(before));
              expect(await pushed['2 good']!(), before);

              final lines = _log(tester).length;
              if (ticked) await togglePush(tester);
              expect(await again(tester, ['2 good']), [
                allOf(startsWith('[*]'), contains('1 gone')),
                if (ticked) '[>] Pushing 1 gone...',
                _alreadyDone('2 good'),
                if (ticked) '[>] Pushing 2 good...',
              ]);
              if (!ticked) {
                expect(
                    _log(tester)
                        .skip(lines)
                        .where((line) => line.contains('2 good')),
                    [_alreadyDone('2 good')]);
              }
              expect(await pushed['2 good']!(),
                  ticked ? await head('2 good') : before);
            });
          });
        }

        // Chỉ dialog này chọn được repo.
        if (name == 'GitCommitDialog') {
          testWidgets('with only a finished repo ticked: says that its new edit '
              'is not committed', (tester) async {
            await tester.runAsync(() async {
              await start(tester, ['2 good']);
              await commit(tester);
              final before = await head('2 good');
              expect(await pushed['2 good']!(), before);
              expect(_log(tester), isNot(contains(contains('already done'))));

              await tester.tap(find.widgetWithText(CheckboxListTile, '1 gone'));
              await tester.pump();
              fill(dir('2 good'), {'a': 'half done'});
              final lines = _log(tester).length;
              await commit(tester);
              expect(_log(tester).skip(lines), [_alreadyDone('2 good')]);
              expect(await head('2 good'), before);
              expect(await pushed['2 good']!(), before);
              expect(File('${dir('2 good')}/a').readAsStringSync(), 'half done');
            });
          });
        }
      });

      testWidgets('nothing to commit any more: that is done', (tester) async {
        await tester.runAsync(() async {
          final repo = await GitRepo.create();
          await addons(repo, ['r']);
          final dir = '${repo.temp}/project/addons/r';
          fill(dir, {'a': 'v2'});
          await open(tester, '${repo.temp}/project', ['r']);
          fill(dir, {'a': 'base\n'});
          await commit(tester);
          expect(_log(tester).last, '[-] No changes to commit');
          expect(_doneCommitting(tester), isTrue);
        });
      });

      testWidgets('a push that fails: the commit is done', (tester) async {
        await tester.runAsync(() async {
          final repo = await GitRepo.create();
          await addons(repo, ['r']);
          final dir = '${repo.temp}/project/addons/r';
          fill(dir, {'a': 'v2'});
          takeAway('$dir.remote');
          await run(tester, '${repo.temp}/project', ['r']);
          expect(_log(tester), contains('[+] Committed successfully!'));
          expect(_log(tester), contains('[-] Push failed for r'));
          expect(_doneCommitting(tester), isTrue);
        });
      });

      for (final command in ['commit', 'push']) {
        testWidgets('the dialog goes away during git $command',
            (tester) async {
          await tester.runAsync(() async {
            final repo = await GitRepo.create();
            const names = ['1 good', '2 gone'];
            final pushed = await addons(repo, names);
            final project = '${repo.temp}/project';
            for (final name in names) {
              fill('$project/addons/$name', {'a': 'v2'});
            }
            await open(tester, project, names);
            takeAway('$project/addons/2 gone');
            final git = repo.hold(command);
            await tester.tap(find.byType(FilledButton));
            await dropGitDialog(tester, git);
            expect(
                await pushed['1 good']!(),
                await repo.run(['rev-parse', 'HEAD'],
                    dir: '$project/addons/1 good'));
            expect(done, name == 'WorkspaceCommitDialog' ? 1 : 0);
          });
        });
      }
    });
  });

  group('GitCommitDialog looks for repos', () {
    /// Một project có `2 good`, thứ có thay đổi, và các thư mục [others].
    Future<(GitRepo, String)> project(List<String> others) async {
      final repo = await GitRepo.create();
      final addons = '${repo.temp}/project/addons';
      for (final name in [...others, '2 good']) {
        fill('$addons/$name', {'a': '1'});
        await repo.run(['init', '-q'], dir: '$addons/$name');
      }
      return (repo, addons);
    }

    Widget dialog(GitRepo repo) => GitCommitDialog(
        projectName: 'p', projectPath: '${repo.temp}/project');

    testWidgets('a folder that cannot be read does not hide the others',
        (tester) async {
      await tester.runAsync(() async {
        final (repo, addons) = await project(['1 locked', '3 locked']);
        for (final name in ['1 locked', '3 locked']) {
          lockFolder('$addons/$name', mode: '000');
        }
        await _open(tester, dialog(repo));
        expect(find.text('2 good'), findsOneWidget);
        expect(_log(tester), unorderedEquals([
          startsWith('[-] 1 locked: '),
          startsWith('[-] 3 locked: '),
        ]));
        await tester.tap(find.byTooltip('Close'));
        await pumpUntil(tester, 'dialog đóng',
            () => find.byType(AlertDialog).evaluate().isEmpty);
      });
    });

    testWidgets('and goes away meanwhile', (tester) async {
      await tester.runAsync(() async {
        final (repo, addons) = await project(['1', '3', '4', '5']);
        final git = repo.hold('status');
        await startGitDialog(tester, dialog(repo));
        await dropGitDialog(tester, git, meanwhile: () {
          for (final name in ['1', '2 good', '3', '4', '5']) {
            lockFolder('$addons/$name', mode: '000');
          }
        });
      });
    });
  });

  group('DiscardConfirmDialog', () {
    Future<void> show(WidgetTester tester, List<GitFileChange> items,
        [String locale = 'en']) async {
      tester.view.physicalSize = const Size(1200, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
          _app(DiscardConfirmDialog(items: items), locale: locale));
      await tester.pumpAndSettle();
    }

    const two = [
      GitFileChange(' M', 'changed'),
      GitFileChange('UU', 'conflict'),
      GitFileChange('D ', 'gone'),
      GitFileChange('A ', 'staged'),
      GitFileChange('R ', 'to', oldPath: 'from'),
      GitFileChange('??', 'one/'),
      GitFileChange('??', 'two/'),
    ];
    const texts = {
      'en': [
        'The following 7 files will be discarded:',
        '2 new files will be permanently deleted from disk.',
        '2 new folders will be permanently deleted with everything inside, '
            'except ignored files.',
      ],
      'vi': [
        'Các file sau sẽ bị discard (7 file):',
        '2 file mới sẽ bị xóa vĩnh viễn khỏi ổ đĩa.',
        '2 thư mục mới sẽ bị xóa vĩnh viễn cùng mọi thứ bên trong, trừ các file '
            'bị git bỏ qua (ignored).',
      ],
      'ko': [
        '다음 7개 파일의 변경 사항이 폐기됩니다:',
        '새 파일 2개가 디스크에서 영구적으로 삭제됩니다.',
        '새 폴더 2개가 무시된(ignored) 파일을 제외한 모든 내용과 함께 영구적으로 삭제됩니다.',
      ],
    };
    texts.forEach((locale, lines) {
      testWidgets('counts new files and new folders apart ($locale)',
          (tester) async {
        await show(tester, two, locale);
        for (final line in lines) {
          expect(find.text(line), findsOneWidget);
        }
        expect(find.textContaining('from → to', findRichText: true),
            findsOneWidget);
      });
    });

    testWidgets('one new file, one new folder', (tester) async {
      await show(tester,
          const [GitFileChange('DU', 'theirs'), GitFileChange('??', 'one/')]);
      expect(find.text('1 new file will be permanently deleted from disk.'),
          findsOneWidget);
      expect(
          find.text('1 new folder will be permanently deleted with everything '
              'inside, except ignored files.'),
          findsOneWidget);
    });

    testWidgets('no warning about new files when there are none',
        (tester) async {
      await show(tester, const [GitFileChange(' M', 'a')]);
      expect(find.textContaining('permanently deleted'), findsNothing);
      expect(find.text('This action cannot be undone.'), findsOneWidget);
    });
  });
}
