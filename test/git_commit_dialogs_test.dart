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
import 'package:odoo_auto_config/services/git_status_parser.dart';
import 'package:odoo_auto_config/widgets/discard_confirm_dialog.dart';
import 'package:odoo_auto_config/widgets/log_output.dart';

import 'support/folders.dart';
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

/// Lần push cuối đã xong. Dialog không chờ output của git, nên các dòng sau `> git push`
/// có thể tới theo thứ tự nào cũng được.
void _expectPushed(WidgetTester tester) {
  final log = _log(tester);
  final start = log.lastIndexOf('> git push');
  expect(start, isNot(-1), reason: log.join('\n'));
  final push = log.sublist(start + 1);
  expect(push.where((line) => line == '[+] Push done'), hasLength(1),
      reason: log.join('\n'));
  expect(push, isNot(contains(startsWith('[-]'))));
}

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
    });
  });

  /// Mở dialog commit mọi repo trong `<project>/addons`, và chờ nó xong.
  final batch = <String,
      Future<void> Function(WidgetTester tester, String project, List<String> names)>{
    'GitCommitDialog': (tester, project, names) async {
      await _open(
          tester, GitCommitDialog(projectName: 'p', projectPath: project));
      await tester.enterText(find.byType(TextField), 'message');
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Commit & Push'));
      await tester.pump();
      await _idle(tester);
    },
    'WorkspaceCommitDialog': (tester, project, names) async {
      var done = false;
      await _open(
          tester,
          WorkspaceCommitDialog(repos: [
            for (final name in names)
              RepoInfo(name: name, path: '$project/addons/$name'),
          ], onDone: () => done = true));
      await tester.enterText(find.byType(TextField), 'message');
      await tester.pump();
      await tester.tap(find.widgetWithIcon(FilledButton, Icons.check));
      await pumpUntil(tester, 'mọi repo', () => done);
      await tester.pump();
    },
  };

  batch.forEach((name, run) {
    group(name, () {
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
          // Xong thì không commit lại được, và đóng được.
          expect(
              tester
                  .widgetList<FilledButton>(find.byType(FilledButton))
                  .where((b) => b.onPressed != null),
              isEmpty);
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
