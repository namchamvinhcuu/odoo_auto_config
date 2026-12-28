// Dialog publish module lên GitHub: một module hỏng không khóa dialog và không chặn các
// module sau. Git là thật, còn github.com là một thư mục và một server trên máy này.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/screens/odoo_workspace/publish_modules_dialog.dart';
import 'package:path/path.dart' as p;

import 'support/folders.dart';
import 'support/git_dialogs.dart';
import 'support/git_remote.dart';
import 'support/git_repo.dart';

/// Mọi request của app tới [server], dù app gọi địa chỉ nào.
class _OnlyServer extends HttpOverrides {
  _OnlyServer(this.server);

  final HttpServer server;

  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      _Client(super.createHttpClient(context), server);
}

class _Client extends Fake implements HttpClient {
  _Client(this._real, this._server);

  final HttpClient _real;
  final HttpServer _server;

  @override
  Future<HttpClientRequest> postUrl(Uri url) =>
      _real.post(_server.address.address, _server.port, url.path);

  @override
  void close({bool force = false}) => _real.close(force: force);
}

void main() {
  late GitRepo repo;

  /// Những repo mà app đã nhờ GitHub tạo.
  late List<String> created;

  String github(String name) =>
      p.join(repo.temp, 'github', 'org', '$name.git');

  String module(String name) => p.join(repo.temp, 'project', 'addons', name);

  /// Project có các module [names], và chỗ của chúng trên "github.com".
  Future<void> project(List<String> names) async {
    repo = await GitRepo.create();
    // Token nằm trong script, nên app không tìm nó trong HOME hay config.
    fill(p.join(repo.temp, 'project'), {
      'git-repositories.sh': 'ORG_NAME="org"\nTOKEN="fake-token"\n',
      for (final name in names) 'addons/$name/a.py': '1\n',
    });
    for (final name in names) {
      await repo.run(['init', '-q', '--bare', github(name)]);
    }
    await repo.run([
      'config', '--file', p.join(repo.temp, 'gitconfig'), //
      'url.file://${repo.temp}/github/.insteadOf', 'https://github.com/',
    ]);

    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    created = [];
    unawaited(server.forEach((request) async {
      final body = jsonDecode(await utf8.decodeStream(request)) as Map;
      final name = body['name'] as String;
      // GitHub từ chối một repo đã có, như khi publish lại.
      request.response.statusCode = created.contains(name) ? 422 : 201;
      if (created.contains(name)) {
        request.response.write(jsonEncode({
          'message': 'Repository creation failed.',
          'errors': [
            {'message': 'name already exists on this account'}
          ],
        }));
      }
      created.add(name);
      await request.response.close();
    }));
    final before = HttpOverrides.current;
    HttpOverrides.global = _OnlyServer(server);
    addTearDown(() => HttpOverrides.global = before);
  }

  /// Các file của [name] trên "github.com"; rỗng khi chưa publish.
  Future<Set<String>> published(String name) async {
    final remote = github(name);
    if ((await repo.refs(dir: remote)).isEmpty) return {};
    return (await repo
            .run(['ls-tree', '-r', '--name-only', 'main'], dir: remote))
        .trim()
        .split('\n')
        .toSet();
  }

  Future<void> open(WidgetTester tester, List<String> names) async {
    await openGitDialog(tester,
        PublishModulesDialog(projectPath: p.join(repo.temp, 'project')));
    for (final name in names) {
      await tester.tap(find.text(name));
      await tester.pump();
    }
  }

  Finder button() => find.byIcon(Icons.cloud_upload).last;

  Future<void> publish(WidgetTester tester) async {
    await tester.tap(button());
    await gitIdle(tester);
  }

  String log(WidgetTester tester) => tester
      .widget<Text>(find.descendant(
          of: find.byType(SelectionArea), matching: find.byType(Text)))
      .textSpan!
      .toPlainText();

  const all = {'.gitignore', 'README.md', 'a.py'};

  // Regression test cho bug B-M1: các lần ghi file này nằm ngoài `try`.
  for (final (what, breaks, reason) in <(
    String,
    void Function() Function(String dir),
    String
  )>[
    ('the folder is gone', takeAway, 'No such file or directory'),
    (
      'the folder is a file now',
      (dir) => takeAway(dir, file: true),
      'Not a directory',
    ),
    (
      '.gitignore cannot be written',
      (dir) {
        lockFolder(dir);
        return () => unlockFolder(dir);
      },
      ".gitignore' (OS Error: Permission denied",
    ),
    (
      'README.md cannot be written',
      (dir) {
        fill(dir, {'.gitignore': ''});
        lockFolder(dir);
        return () => unlockFolder(dir);
      },
      "README.md' (OS Error: Permission denied",
    ),
  ]) {
    testWidgets('$what: the other modules are published, and it can be tried '
        'again', (tester) async {
      await tester.runAsync(() async {
        const names = ['mod1', 'mod2', 'mod3'];
        await project(names);
        await open(tester, names);
        final repair = breaks(module('mod1'));
        await publish(tester);
        expect(
            RegExp('^Failed to publish .*', multiLine: true)
                .allMatches(log(tester))
                .map((m) => m[0]),
            [allOf(startsWith('Failed to publish mod1: '), contains(reason))]);
        expect(await published('mod1'), isEmpty);
        expect(await published('mod2'), all);
        expect(await published('mod3'), all);
        expect(log(tester), contains('Successfully published mod3'));

        // Chỉ module hỏng còn được chọn.
        expect(log(tester), endsWith('\n[\u2717] mod1\n'));
        expect(log(tester), isNot(contains('Done.')));
        repair();
        await publish(tester);
        expect(log(tester), endsWith('\nDone.\n'));
        expect(log(tester), isNot(contains('mod2')));
        expect(log(tester), contains('Successfully published mod1'));
        expect(await published('mod1'), all);
        await closeGitDialog(tester);
      });
    });
  }

  // Regression test cho bug B-M8: push hỏng một lần thì không publish được nữa.
  group('a publish whose push failed', () {
    Future<List<String>> commits(String name) async =>
        (await repo.run(['log', '--format=%s', 'main'], dir: github(name)))
            .trim()
            .split('\n');

    Finder unfinished(String name) => find.descendant(
        of: find.widgetWithText(ListTile, name),
        matching: find.text('Unfinished: publish it again'));

    testWidgets('goes through the second time', (tester) async {
      await tester.runAsync(() async {
        await project(['mod1', 'mod2']);
        await open(tester, ['mod1', 'mod2']);
        final back = takeAway(github('mod1'));
        await publish(tester);
        expect(log(tester), contains('does not appear to be a git repository'));
        expect(log(tester), endsWith('\n[\u2717] mod1\n'));
        expect(log(tester), isNot(contains('Done.')));
        expect(await published('mod2'), all);

        back();
        await publish(tester);
        expect(log(tester), contains('Successfully published mod1'));
        expect(log(tester), endsWith('\nDone.\n'));
        expect(await published('mod1'), all);
        expect(await commits('mod1'), ['Initial commit']);
        await closeGitDialog(tester);
      });
    });

    testWidgets('is listed as unfinished, and takes what changed since',
        (tester) async {
      await tester.runAsync(() async {
        await project(['mod1', 'mod2', 'mod3']);
        // Thiết lập riêng của người dùng, không có URL nào.
        for (final (key, value) in [
          ('remote.origin.prune', 'true'),
          (
            'remote.upstream.fetch',
            '+refs/heads/*:refs/remotes/upstream/*',
          ),
        ]) {
          await repo.run([
            'config', '--file', p.join(repo.temp, 'gitconfig'), key, value, //
          ]);
        }
        await open(tester, ['mod1', 'mod2']);
        final back = takeAway(github('mod1'));
        await publish(tester);
        back();
        await closeGitDialog(tester);
        await tester.pumpWidget(const SizedBox());

        fill(module('mod1'), {'b.py': '1\n'});
        await open(tester, []);
        expect(find.text('mod2'), findsNothing);
        expect(unfinished('mod1'), findsOneWidget);
        expect(find.text('mod3'), findsOneWidget);
        expect(unfinished('mod3'), findsNothing);
        await tester.tap(find.text('mod1'));
        await tester.pump();
        await publish(tester);
        expect(log(tester), endsWith('\nDone.\n'));
        expect(await published('mod1'), {...all, 'b.py'});
        expect(await commits('mod1'), ['Initial commit', 'Initial commit']);
        expect(find.text('mod1'), findsOneWidget);
        expect(unfinished('mod1'), findsNothing);
      });
    });

    testWidgets('by an older version: the token leaves the url',
        (tester) async {
      await tester.runAsync(() async {
        await project(['mod1']);
        final dir = module('mod1');
        await repo.run(['init', '-q'], dir: dir);
        await repo.run(['add', '-A'], dir: dir);
        await repo.run(['commit', '-q', '-m', 'Initial commit'], dir: dir);
        await repo.run([
          'remote', 'add', 'origin', //
          'https://x-access-token:fake-token@github.com/org/mod1.git',
        ], dir: dir);
        await open(tester, []);
        expect(unfinished('mod1'), findsOneWidget);
        await tester.tap(find.text('mod1'));
        await tester.pump();
        await publish(tester);
        expect(await published('mod1'), all);
        expect(log(tester), isNot(contains('fake-token')));
        expect(
            File(p.join(dir, '.git', 'config')).readAsStringSync(),
            allOf(contains('url = https://github.com/org/mod1.git\n'),
                isNot(contains('fake-token'))));
      });
    });

    testWidgets('never puts the token in the log', (tester) async {
      await tester.runAsync(() async {
        await project(['mod1']);
        repo.beforeGit('''
[ "\$1" != push ] || {
  echo 'out fake-token'; echo 'err fake-token' >&2; exit 1
}''');
        await open(tester, ['mod1']);
        await publish(tester);
        expect(log(tester), contains('err ***\nout ***\n'));
        expect(log(tester), isNot(contains('fake-token')));
      });
    });

    // `git commit` nói lý do này trên stdout.
    testWidgets('a commit that fails says why', (tester) async {
      await tester.runAsync(() async {
        await project(['mod1']);
        fill(module('mod1'), {'.gitignore': '*\n'});
        await open(tester, ['mod1']);
        await publish(tester);
        expect(log(tester), contains('nothing to commit'));
        expect(log(tester), endsWith('\n[\u2717] mod1\n'));
        expect(await published('mod1'), isEmpty);
      });
    });
  });

  // Regression test cho bug B-M7: publish commit việc dở của người dùng và đổi remote.
  group('a repo of somebody else', () {
    /// Module [name] thành một repo [kind], với một file chưa commit. Trừ `no remote` và
    /// `other remote`, origin là chỗ mà app sẽ publish.
    Future<void> foreign(String name, String kind) async {
      final dir = module(name);
      Future<void> git(List<String> args) => repo.run(args, dir: dir);
      switch (kind) {
        case 'worktree':
          Directory(dir).deleteSync(recursive: true);
          await repo.commit({kind: '1\n'});
          await repo.run(['worktree', 'add', '-q', '-b', 'side', dir]);
        case 'submodule':
          Directory(dir).deleteSync(recursive: true);
          await repo.commit({kind: '1\n'});
          final project = p.join(repo.temp, 'project');
          await repo.run(['init', '-q'], dir: project);
          await repo.run([
            'submodule', '--quiet', 'add', repo.root, 'addons/$name', //
          ], dir: project);
        default:
          await git(['init', '-q']);
          await git(['add', '-A']);
          await git([
            'commit', '-q', '-m', //
            kind == 'commit' ? 'my work' : 'Initial commit',
          ]);
          if (kind != 'no remote') {
            final owner = kind == 'other remote' ? 'me' : 'org';
            await git([
              'remote', 'add', 'origin', //
              'https://github.com/$owner/$name.git',
            ]);
          }
          if (kind == 'tag') await git(['tag', 'v1']);
          if (kind == 'branch') await git(['branch', 'dev']);
          if (kind == 'detached') await git(['checkout', '-q', '--detach']);
      }
      fill(dir, {'wip.py': 'wip\n'});
    }

    const kinds = [
      'submodule', 'worktree', 'no remote', 'other remote', 'tag', 'branch', //
      'commit', 'detached',
    ];

    testWidgets('is not listed', (tester) async {
      await tester.runAsync(() async {
        await project(['fresh', ...kinds]);
        for (final kind in kinds) {
          await foreign(kind, kind);
        }
        final before = snapshot(repo.temp)..remove('env.log');
        await open(tester, []);
        expect(
            tester
                .widgetList<ListTile>(find.byType(ListTile))
                .map((tile) => (tile.title as Text).data),
            ['fresh']);
        expect(snapshot(repo.temp)..remove('env.log'), before);
      });
    });

    for (final kind in kinds) {
      testWidgets('is refused when it came after the list was made ($kind)',
          (tester) async {
        await tester.runAsync(() async {
          await project(['mod1', 'mod2']);
          await open(tester, ['mod1', 'mod2']);
          await foreign('mod1', kind);
          final before = snapshot(module('mod1'));
          await publish(tester);
          expect(
              log(tester),
              contains('Failed to publish mod1: '
                  'this folder already is a git repository of its own\n'));
          expect(log(tester), endsWith('\n[\u2717] mod1\n'));
          expect(snapshot(module('mod1')), before);
          expect(created, ['mod2']);
          expect(await published('mod2'), all);
          await closeGitDialog(tester);
        });
      });
    }
  });

  testWidgets('the dialog goes away while git runs', (tester) async {
    await tester.runAsync(() async {
      await project(['mod1', 'mod2']);
      await open(tester, ['mod1', 'mod2']);
      takeAway(module('mod2'));
      final git = repo.hold('init');
      await tester.tap(button());
      await dropGitDialog(tester, git);
      expect(await published('mod1'), all);
      expect(await published('mod2'), isEmpty);
    });
  });

  // Lúc đang tìm module thì dialog chưa khóa, nên người dùng đóng được nó.
  for (final readable in [true, false]) {
    testWidgets('closed while it looks for modules (script readable: $readable)',
        (tester) async {
      await tester.runAsync(() async {
        await project(['mod1']);
        if (!readable) {
          lockFolder(p.join(repo.temp, 'project', 'git-repositories.sh'),
              mode: '000');
        }
        final dialog =
            PublishModulesDialog(projectPath: p.join(repo.temp, 'project'));
        await startGitDialog(tester, dialog);
        await tester.pump();
        expect(find.byType(CircularProgressIndicator), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
        await Future<void>.delayed(const Duration(milliseconds: 500));
        await tester.pump();
        expect(tester.takeException(), isNull);

        // Để mở thì thấy kết quả, tức là việc tìm đi tới cùng.
        await openGitDialog(tester, dialog);
        expect(find.text('mod1'), readable ? findsOneWidget : findsNothing);
        expect(find.textContaining('Permission denied'),
            readable ? findsNothing : findsOneWidget);
      });
    });
  }
}
