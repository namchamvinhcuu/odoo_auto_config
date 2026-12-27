// Hai dialog commit (Other Projects và Odoo Workspace) trên repo git thật: danh sách,
// commit và Discard phải đúng với mọi tên file. Kèm hộp xác nhận Discard.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/constants/app_constants.dart';
import 'package:odoo_auto_config/l10n/app_localizations.dart';
import 'package:odoo_auto_config/screens/odoo_workspace/repo_commit_dialog.dart';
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

Future<void> _untick(WidgetTester tester, String row) async {
  await tester.tap(find.byWidgetPredicate((w) =>
      w is CheckboxListTile && _text(w) == row));
  await tester.pump();
}

/// Commit phần đang chọn, không push.
Future<void> _commit(WidgetTester tester) async {
  await tester.tap(find.text('Push after commit'));
  await tester.enterText(find.byType(TextField), 'message');
  await tester.pump();
  await tester.tap(find.widgetWithIcon(FilledButton, Icons.check));
  await tester.pump();
  await _idle(tester);
}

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

      testWidgets('a file that cannot be added stops the commit',
          (tester) async {
        await tester.runAsync(() async {
          final repo = await GitRepo.create(committed: {'a': 'v1'});
          fill(repo.root, {'a': 'v2', 'vanished': 'x'});
          await _open(tester, dialog(repo.root));
          repo.delete('vanished');
          await _commit(tester);
          expect(_log(tester), contains('[-] git add failed for: vanished'));
          expect(await repo.run(['rev-list', '--count', 'HEAD']), '1\n');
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
