// Regression test cho bug A2: mỗi cửa sổ lưu lại cả danh sách tài khoản Git mà nó
// đang giữ, nên thao tác ở một cửa sổ cũ xóa mất tài khoản và token mà cửa sổ kia
// vừa thêm hoặc sửa.
//
// Hai `ProviderContainer` là hai cửa sổ, dùng chung một file thật trong thư mục
// tạm, xem `support/redirect_config_io.dart`. Mọi token đều là chuỗi giả.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/providers/settings_provider.dart';
import 'package:path/path.dart' as p;

import 'support/redirect_config_io.dart';

/// Không dò Python, Docker và PostgreSQL thật.
class _GitOnlySettings extends SettingsNotifier {
  @override
  Future<void> scanEnvironment() async {}
}

typedef _Account = Map<String, dynamic>;

void main() {
  _Account account(String name) => {
        'name': name,
        'username': '$name-user',
        'email': '$name@example.com',
        'token': 'token-$name',
      };
  final a = account('a');
  final b = account('b');
  final c = account('c');
  final d = account('d');

  late File config;
  late RedirectConfigIO io;
  late ProviderContainer other;
  late ProviderContainer stale;

  SettingsNotifier git(ProviderContainer window) =>
      window.read(settingsProvider.notifier);

  Future<T> isolated<T>(Future<T> Function() body) =>
      IOOverrides.runWithIOOverrides(body, io);

  ProviderContainer openWindow() {
    final window = ProviderContainer(
        overrides: [settingsProvider.overrideWith(_GitOnlySettings.new)]);
    addTearDown(window.dispose);
    return window;
  }

  /// Lưu [accounts], rồi mở hai cửa sổ cùng thấy chúng.
  Future<void> start(List<_Account> accounts, {String? defaultName}) async {
    await config.writeAsString(jsonEncode({
      'settings': {
        'locale': 'vi',
        'gitAccounts': accounts,
        'defaultGitAccount': defaultName,
      },
    }));
    await isolated(git(other).reloadGitAccounts);
    await isolated(git(stale).reloadGitAccounts);
    expect(stale.read(settingsProvider).gitAccounts, accounts);
  }

  /// Cửa sổ kia thay đổi; cửa sổ [stale] không biết.
  Future<void> inOtherWindow(
          Future<GitAccountResult> Function(SettingsNotifier git) change) async =>
      expect(await isolated(() => change(git(other))), GitAccountResult.saved);

  Future<GitAccountResult> inStaleWindow(
          Future<GitAccountResult> Function(SettingsNotifier git) change) =>
      isolated(() => change(git(stale)));

  /// File và cửa sổ [stale] đều có đúng nội dung này.
  Future<void> expectSaved(List<_Account> accounts, String defaultName) async {
    expect(jsonDecode(await config.readAsString()), {
      'settings': {
        'locale': 'vi',
        'gitAccounts': accounts,
        'defaultGitAccount': defaultName,
      },
    });
    final shown = stale.read(settingsProvider);
    expect(shown.gitAccounts, accounts);
    expect(shown.defaultGitAccount, defaultName);
  }

  setUp(() async {
    final created = await Directory.systemTemp.createTemp('oac_two_windows_');
    final temp = Directory(await created.resolveSymbolicLinks());
    addTearDown(() => temp.delete(recursive: true));
    config = File(p.join(temp.path, configFileName));
    io = RedirectConfigIO(temp.path)..checkRedirected();
    other = openWindow();
    stale = openWindow();
  });

  group('after another window added an account and changed a token', () {
    final newB = {...b, 'token': 'new-token-b'};

    for (final (name, change, accounts, defaultName) in <(
      String,
      Future<GitAccountResult> Function(SettingsNotifier),
      List<_Account>,
      String
    )>[
      ('add', (git) => git.addGitAccount(d), [a, newB, c, d], 'a'),
      (
        'edit',
        (git) => git.editGitAccount(a, {...a, 'email': 'new@example.com'}),
        [
          {...a, 'email': 'new@example.com'},
          newB,
          c,
        ],
        'a',
      ),
      ('delete', (git) => git.deleteGitAccount(a), [newB, c], 'b'),
      ('set default', (git) => git.setDefaultGitAccount('b'), [a, newB, c], 'b'),
    ]) {
      test('$name in a stale window keeps both', () async {
        await start([a, b], defaultName: 'a');
        await inOtherWindow((git) => git.addGitAccount(c));
        await inOtherWindow((git) => git.editGitAccount(b, newB));

        expect(await inStaleWindow(change), GitAccountResult.saved);

        await expectSaved(accounts, defaultName);
      });
    }
  });

  test('an account added to a list that only looks empty is not the default',
      () async {
    await start([]);
    await inOtherWindow((git) => git.addGitAccount(a));

    await inStaleWindow((git) => git.addGitAccount(b));

    await expectSaved([a, b], 'a');
  });

  test('deleting an account that is not the default keeps the default',
      () async {
    await start([a, b, c], defaultName: 'b');

    await inStaleWindow((git) => git.deleteGitAccount(c));

    await expectSaved([a, b], 'b');
  });

  group('an edit saves only the changed fields', () {
    test('an email here and a token there both survive', () async {
      await start([a], defaultName: 'a');
      await inOtherWindow(
          (git) => git.editGitAccount(a, {...a, 'token': 'new-token'}));

      await inStaleWindow(
          (git) => git.editGitAccount(a, {...a, 'email': 'new@example.com'}));

      await expectSaved([
        {...a, 'token': 'new-token', 'email': 'new@example.com'},
      ], 'a');
    });

    test('unknown, untouched and missing fields stay as they are', () async {
      // Dialog trả mọi giá trị dạng chuỗi, và chuỗi rỗng cho mục không có.
      final shown = {
        'name': 'a',
        'username': 7,
        'token': 'token-a',
        'sshKey': {'path': '/k'},
      };
      await start([shown], defaultName: 'a');

      await inStaleWindow((git) => git.editGitAccount(shown, {
            'name': 'a',
            'username': '7',
            'email': '',
            'token': 'new-token',
          }));

      await expectSaved([
        {...shown, 'token': 'new-token'},
      ], 'a');
    });

    test('a cleared field is saved', () async {
      await start([a], defaultName: 'a');

      await inStaleWindow((git) => git.editGitAccount(a, {...a, 'email': ''}));

      await expectSaved([
        {...a, 'email': ''},
      ], 'a');
    });
  });

  group('renaming', () {
    final renamed = {...a, 'name': 'renamed'};

    test('the default account moves the default', () async {
      await start([a, b], defaultName: 'a');

      expect(await inStaleWindow((git) => git.editGitAccount(a, renamed)),
          GitAccountResult.saved);

      await expectSaved([renamed, b], 'renamed');
    });

    test('keeps the default that another window chose', () async {
      await start([a, b], defaultName: 'a');
      await inOtherWindow((git) => git.setDefaultGitAccount('b'));

      await inStaleWindow((git) => git.editGitAccount(a, renamed));

      await expectSaved([renamed, b], 'b');
    });
  });

  group('a refused change writes nothing and shows the file', () {
    for (final (name, result, change) in <(
      String,
      GitAccountResult,
      Future<GitAccountResult> Function(SettingsNotifier)
    )>[
      (
        'adding a name another window took',
        GitAccountResult.nameTaken,
        (git) => git.addGitAccount({...c, 'token': 'other-token'}),
      ),
      (
        'renaming to a name another window took',
        GitAccountResult.nameTaken,
        (git) => git.editGitAccount(a, {...a, 'name': 'c'}),
      ),
      (
        'editing a deleted account',
        GitAccountResult.missing,
        (git) => git.editGitAccount(b, {...b, 'token': 'new-token'}),
      ),
      (
        'deleting a deleted account',
        GitAccountResult.missing,
        (git) => git.deleteGitAccount(b),
      ),
      (
        'making a deleted account the default',
        GitAccountResult.missing,
        (git) => git.setDefaultGitAccount('b'),
      ),
    ]) {
      test(name, () async {
        await start([a, b], defaultName: 'a');
        await inOtherWindow((git) => git.addGitAccount(c));
        await inOtherWindow((git) => git.deleteGitAccount(b));
        final before = await config.readAsBytes();
        final modified = (await config.stat()).modified;

        expect(await inStaleWindow(change), result);

        expect(await config.readAsBytes(), before);
        expect((await config.stat()).modified, modified);
        await expectSaved([a, c], 'a');
      });
    }
  });

  group('of two accounts with one name', () {
    final first = {...a, 'token': 'token-1'};
    final second = {...a, 'token': 'token-2'};

    test('the edited one changes', () async {
      await start([b, first, second], defaultName: 'b');
      final edited = {...second, 'email': 'new@example.com'};

      expect(await inStaleWindow((git) => git.editGitAccount(second, edited)),
          GitAccountResult.saved);

      await expectSaved([b, first, edited], 'b');
    });

    test('the deleted one goes', () async {
      await start([b, first, second], defaultName: 'b');

      await inStaleWindow((git) => git.deleteGitAccount(second));

      await expectSaved([b, first], 'b');
    });

    // Regression test cho bug: không thấy đúng tài khoản thì lấy tài khoản đầu
    // tiên cùng tên, nên tài khoản còn lại bị xóa hoặc mất token.
    group('the other one is never taken for it:', () {
      Future<void> expectMissing(
          Future<GitAccountResult> Function(SettingsNotifier git) change,
          List<_Account> accounts) async {
        final before = await config.readAsBytes();

        expect(await inStaleWindow(change), GitAccountResult.missing);

        expect(await config.readAsBytes(), before);
        await expectSaved(accounts, 'b');
      }

      test('deleting one row twice at once', () async {
        await start([first, second, b], defaultName: 'b');

        final results = await isolated(() => Future.wait([
              git(stale).deleteGitAccount(second),
              git(stale).deleteGitAccount(second),
            ]));

        expect(results, [GitAccountResult.saved, GitAccountResult.missing]);
        await expectSaved([first, b], 'b');
      });

      test('deleting one row twice in turn', () async {
        await start([first, second, b], defaultName: 'b');
        expect(await inStaleWindow((git) => git.deleteGitAccount(second)),
            GitAccountResult.saved);

        await expectMissing((git) => git.deleteGitAccount(second), [first, b]);
      });

      test('editing one whose token another window changed', () async {
        final changed = {...second, 'token': 'token-3'};
        await start([first, second, b], defaultName: 'b');
        await inOtherWindow((git) => git.editGitAccount(second, changed));

        await expectMissing(
            (git) => git
                .editGitAccount(second, {...second, 'email': 'new@example.com'}),
            [first, changed, b]);
      });

      test('saving a dialog on one that is gone, after a reload', () async {
        await start([first, second, b], defaultName: 'b');
        await inOtherWindow((git) => git.deleteGitAccount(second));
        await isolated(git(stale).reloadGitAccounts);
        expect(stale.read(settingsProvider).gitAccounts, [first, b]);

        await expectMissing(
            (git) =>
                git.editGitAccount(second, {...second, 'token': 'new-token'}),
            [first, b]);
      });

      test('when only the file has the second one', () async {
        final changed = {...first, 'token': 'token-3'};
        await start([first, b], defaultName: 'b');
        // Bản app cũ cho thêm tên trùng.
        await config.writeAsString(jsonEncode({
          'settings': {
            'locale': 'vi',
            'gitAccounts': [second, changed, b],
            'defaultGitAccount': 'b',
          },
        }));

        await expectMissing(
            (git) => git.deleteGitAccount(first), [second, changed, b]);
      });
    });

    // Regression test cho bug: tài khoản mặc định bị đổi dù vẫn còn một tài khoản
    // mang tên đó. `b` đứng đầu, vì xóa thì mặc định chuyển sang tài khoản đầu.
    for (final (which, one, rest) in [
      ('first', first, second),
      ('second', second, first),
    ]) {
      test('renaming the $which keeps the default on the other', () async {
        final renamed = {...one, 'name': 'renamed'};
        await start([b, first, second], defaultName: 'a');

        expect(await inStaleWindow((git) => git.editGitAccount(one, renamed)),
            GitAccountResult.saved);

        await expectSaved(
            which == 'first' ? [b, renamed, rest] : [b, rest, renamed], 'a');
      });

      test('deleting the $which keeps the default on the other', () async {
        await start([b, first, second], defaultName: 'a');

        expect(await inStaleWindow((git) => git.deleteGitAccount(one)),
            GitAccountResult.saved);

        await expectSaved([b, rest], 'a');
      });
    }
  });
}
