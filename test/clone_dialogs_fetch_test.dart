// Hai dialog clone, với origin là repo thật trong thư mục tạm. Regression test cho bug B-M9:
// sau một clone nông, app fetch mọi nhánh và tải lại đúng phần lịch sử vừa bỏ qua.

import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/constants/app_constants.dart';
import 'package:odoo_auto_config/screens/profile/clone_odoo_dialog.dart';
import 'package:odoo_auto_config/widgets/clone_repository_dialog.dart';
import 'package:path/path.dart' as p;

import 'support/fake_folder_picker.dart';
import 'support/git_dialogs.dart';
import 'support/git_remote.dart';
import 'support/git_repo.dart';
import 'support/widget_io.dart';

final _version = OdooVersions.oldest;

/// Mở từng dialog, chọn [shallow], bấm clone và trả về thư mục của bản clone.
final _dialogs = <String,
    Future<String> Function(WidgetTester tester, GitRepo repo, bool shallow)>{
  'CloneRepositoryDialog': (tester, repo, shallow) async {
    await openGitDialog(tester, CloneRepositoryDialog(initialBaseDir: repo.temp));
    await tester.enterText(
        find.widgetWithText(TextField, 'Repository URL'),
        'file://${repo.remotePath()}');
    await tester.enterText(
        find.widgetWithText(TextField, 'Target Folder (optional)'), 'cloned');
    await tester.enterText(
        find.widgetWithText(TextField, 'Branch (optional)'), '$_version.0');
    if (!shallow) await tester.tap(find.byType(CheckboxListTile));
    await tester.pump();
    await tester.tap(find.text('Clone Repo'));
    await _finished(tester);
    return p.join(repo.temp, 'cloned', 'origin');
  },
  'CloneOdooDialog': (tester, repo, shallow) async {
    FilePicker.platform = FakeFolderPicker(repo.temp);
    await openGitDialog(
        tester, CloneOdooDialog(version: _version, onCloned: (_) {}));
    await tapAndSettle(tester, find.byIcon(Icons.folder_open));
    if (!shallow) await tester.tap(find.byType(CheckboxListTile));
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Clone Odoo'));
    await _finished(tester);
    return p.join(repo.temp, 'odoo$_version');
  },
};

/// Dialog không báo bận ngay khi bấm, nên chờ câu trả lời của nó.
Future<void> _finished(WidgetTester tester) async {
  await pumpUntil(
      tester,
      'clone xong',
      () =>
          find.byType(AlertDialog).evaluate().isEmpty ||
          gitLog(tester).any((line) =>
              line.startsWith('[ERROR]') || line.contains('successfully!')));
  await gitIdle(tester);
}

void main() {
  /// origin có `<version>.0` (hai commit) và các nhánh khác. URL cố định của Odoo dẫn tới
  /// nó; https bị cấm, nên nếu không thì git báo lỗi chứ không ra mạng.
  Future<GitRepo> origin() async {
    final repo = await GitRemote.withBranches();
    await repo.run(['push', '-q', 'origin', 'work:refs/heads/$_version.0']);
    final config = p.join(repo.temp, 'gitconfig');
    for (final (key, value) in [
      ('protocol.https.allow', 'never'),
      (
        'url.file://${repo.remotePath()}.insteadOf',
        'https://github.com/odoo/odoo.git',
      ),
    ]) {
      await repo.run(['config', '--file', config, key, value]);
    }
    repo.takeCommands();
    return repo;
  }

  _dialogs.forEach((name, clone) {
    group(name, () {
      testWidgets('a shallow clone is not followed by a fetch', (tester) async {
        await tester.runAsync(() async {
          final repo = await origin();
          final dir = await clone(tester, repo, true);
          final commands = repo.takeCommands().map((c) => c.split(' ').first);
          expect(commands, contains('clone'));
          expect(commands, isNot(contains('fetch')));
          expect((await repo.run(['rev-list', '--count', '--all'], dir: dir)).trim(),
              '1');
          expect((await repo.refs(dir: dir)).keys.where((r) => r.contains('/origin/')),
              ['refs/remotes/origin/$_version.0']);
        });
      });

      testWidgets('a full clone lists all branches', (tester) async {
        await tester.runAsync(() async {
          final repo = await origin();
          final dir = await clone(tester, repo, false);
          expect(
              (await repo.refs(dir: dir)).keys,
              containsAll([
                for (final branch in ['main', 'dev', 'work', '$_version.0'])
                  'refs/remotes/origin/$branch',
              ]));
          expect((await repo.run(['rev-parse', '--is-shallow-repository'], dir: dir))
              .trim(), 'false');
        });
      });

      testWidgets('a failed fetch does not spoil a finished clone',
          (tester) async {
        await tester.runAsync(() async {
          final repo = await origin();
          repo.breakGit('fetch', reason: 'fatal: no network');
          final dir = await clone(tester, repo, false);
          expect(File(p.join(dir, 'work.txt')).existsSync(), isTrue);
          if (name == 'CloneOdooDialog') {
            expect(
                gitLog(tester),
                containsAllInOrder([
                  '[WARN] Could not update from the remote, so what is shown about it '
                      'may be out of date: fatal: no network',
                  '[+] Odoo $_version.0 cloned successfully!',
                ]));
          } else {
            // Dialog này tự đóng và trả về kết quả.
            await tester.pump(const Duration(milliseconds: 400));
            expect(find.byType(CloneRepositoryDialog), findsNothing);
          }
        });
      });
    });
  });
}
