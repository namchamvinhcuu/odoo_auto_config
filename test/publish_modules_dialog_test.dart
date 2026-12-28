// Dialog publish module lên GitHub: một module hỏng không khóa dialog và không chặn các
// module sau. Git là thật, còn github.com là một thư mục và một server trên máy này.

import 'dart:async';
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
      await repo.run([
        'init', '-q', '--bare', //
        p.join(repo.temp, 'github', 'org', '$name.git'),
      ]);
    }
    await repo.run([
      'config', '--file', p.join(repo.temp, 'gitconfig'), //
      'url.file://${repo.temp}/github/.insteadOf', 'https://github.com/',
    ]);

    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    unawaited(server.forEach((request) async {
      await request.drain<void>();
      request.response.statusCode = 201;
      await request.response.close();
    }));
    final before = HttpOverrides.current;
    HttpOverrides.global = _OnlyServer(server);
    addTearDown(() => HttpOverrides.global = before);
  }

  /// Các file của [name] trên "github.com"; rỗng khi chưa publish.
  Future<Set<String>> published(String name) async {
    final remote = p.join(repo.temp, 'github', 'org', '$name.git');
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

        repair();
        for (final name in ['mod2', 'mod3']) {
          await tester.tap(find.text(name));
          await tester.pump();
        }
        await publish(tester);
        expect(log(tester), contains('Successfully published mod1'));
        expect(await published('mod1'), all);
        await closeGitDialog(tester);
      });
    });
  }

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
