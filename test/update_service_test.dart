// `UpdateService`: hỏi bản mới, và cài nó. Regression test cho bug D6 (hỏng giữa chừng
// thì mất app), D15 (không có file cho máy này) và D16 (không hỏi được mà báo là mới nhất).
//
// GitHub là `support/fake_releases.dart`. Lần cài thành công chạy trong một tiến trình
// riêng: script chờ tiến trình đó kết thúc, và ghi log vào HOME.

import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/services/app_shutdown.dart';
import 'package:odoo_auto_config/services/instance_service.dart';
import 'package:odoo_auto_config/services/update_service.dart';
import 'package:path/path.dart' as p;

import 'support/fake_gh.dart';
import 'support/fake_odoo.dart';
import 'support/fake_releases.dart';
import 'support/folders.dart';
import 'support/home_io.dart';

UpdateInfo _info(String latest, String current, {String? url}) => UpdateInfo(
    latestVersion: latest, currentVersion: current, downloadUrl: url);

void main() {
  group('checkForUpdate', () {
    late FakeReleases releases;

    setUp(() async => releases = await FakeReleases.start());

    test('finds the newer version and the file for this platform', () async {
      releases.size = 12345;

      final info = await UpdateService.checkForUpdate();

      final name = Platform.isMacOS
          ? 'App-macOS.zip'
          : Platform.isWindows
              ? 'App.exe'
              : 'App.AppImage';
      expect(info.hasUpdate, isTrue);
      expect(info.latestVersion, '99.0.0');
      expect(info.currentVersion, UpdateService.getCurrentVersion());
      expect(info.assetName, name);
      expect(info.assetSize, 12345);
      expect(info.downloadUrl, endsWith('/$name'));
      expect(info.releaseUrl, FakeReleases.page);
    });

    for (final (what, version) in [
      ('the same', UpdateService.getCurrentVersion()),
      ('an older', '0.0.1'),
    ]) {
      test('$what version is no update', () async {
        releases.version = version;

        final info = await UpdateService.checkForUpdate();

        expect(info.latestVersion, version);
        expect(info.hasUpdate, isFalse);
      });
    }

    test('a release without a file for this platform is still an update',
        () async {
      releases.hasFiles = false;

      final info = await UpdateService.checkForUpdate();

      expect(info.hasUpdate, isTrue);
      expect(info.downloadUrl, isNull);
      expect(info.releaseUrl, FakeReleases.page);
    });

    // Trước đây mọi trường hợp này đều thành "đang dùng bản mới nhất".
    group('throws when', () {
      test('nobody answers', () async {
        await releases.stop();
        await expectLater(
            UpdateService.checkForUpdate(), throwsA(isA<ProcessException>()));
      });

      test('GitHub refuses', () async {
        releases
          ..status = HttpStatus.forbidden
          ..answer = '{"message": "API rate limit exceeded"}';
        await expectLater(
            UpdateService.checkForUpdate(),
            throwsA(isA<ProcessException>()
                .having((e) => e.message, 'message', contains('403'))));
      });

      for (final (what, answer) in [
        ('a login page answers', '<html>Sign in to the Wi-Fi</html>'),
        ('the answer is empty', ''),
        ('there is no tag_name', '{"message": "moved"}'),
        ('the tag_name is empty', '{"tag_name": "v", "assets": []}'),
      ]) {
        test(what, () async {
          releases.answer = answer;
          await expectLater(UpdateService.checkForUpdate(),
              throwsA(isA<FormatException>()));
          expect(releases.checks, 1);
        });
      }
    });
  });

  test('versions are compared as numbers', () {
    expect(_info('2.3.10', '2.3.9').hasUpdate, isTrue);
    expect(_info('2.3.9', '2.3.10').hasUpdate, isFalse);
    expect(_info('2.4', '2.3.9').hasUpdate, isTrue);
    expect(_info('2.3', '2.3.0').hasUpdate, isFalse);
    expect(_info('2.3.0.1', '2.3.0').hasUpdate, isTrue);
  });

  test('the app installs an update only with a file and something to replace',
      () {
    addTearDown(() => UpdateService.installedAppForTest = null);

    UpdateService.installedAppForTest = '/apps/App';
    expect(_info('2', '1', url: 'http://x').canInstall, isTrue);
    expect(_info('2', '1').canInstall, isFalse);

    UpdateService.installedAppForTest = null;
    // Test chạy từ một thư mục build, như một bản cài từ .deb.
    expect(_info('2', '1', url: 'http://x').canInstall, Platform.isWindows);
  });

  group('install', () {
    late FakeReleases releases;
    late String temp;
    late String folder;
    late List<String> events;

    setUp(() async {
      releases = await FakeReleases.start();
      final created = Directory.systemTemp.createTempSync('update_install_');
      addTearDown(() => created.deleteSync(recursive: true));
      temp = created.resolveSymbolicLinksSync();
      IOOverrides.global = HomeIO(temp)..checkRedirected();
      addTearDown(() => IOOverrides.global = null);
      await InstanceService.register();

      folder = p.join(temp, 'apps');
      UpdateService.installedAppForTest =
          writeScript(p.join(folder, 'App'), 'echo old >> "$temp/started"');
      addTearDown(() => UpdateService.installedAppForTest = null);

      events = [];
      final stopServers = AppShutdown.stopServers;
      final exitApp = AppShutdown.exitApp;
      addTearDown(() {
        AppShutdown.stopServers = stopServers;
        AppShutdown.exitApp = exitApp;
        AppShutdown.reset();
      });
      AppShutdown.reset();
      AppShutdown.stopServers = () async => events.add('stop servers');
      AppShutdown.exitApp = (code) => events.add('exit $code');
    });

    /// Lỗi của lần cài. Không file nào khác đi, nên cũng không có `.quit_all`, và
    /// không cửa sổ nào đóng.
    Future<Object> failedInstall() async {
      final before = snapshot(temp);
      final info = await UpdateService.checkForUpdate();
      Object? error;
      try {
        await UpdateService.install(info);
      } catch (e) {
        error = e;
      }
      expect(snapshot(temp), before);
      expect(events, isEmpty);
      return error!;
    }

    test('a read-only folder: throws before the download, changes nothing',
        () async {
      lockFolder(folder);

      final error = await failedInstall();

      expect(error, isA<FileSystemException>());
      expect('$error', contains('Permission denied'));
      expect(releases.downloads, 0);
    });

    test('a file that is gone from GitHub: throws, changes nothing', () async {
      expect(
          await failedInstall(),
          isA<UpdateDownloadException>()
              .having((e) => '$e', 'text', contains('404')));
      expect(releases.downloads, 1);
    });

    test('a download that breaks off: throws, changes nothing', () async {
      releases
        ..app = '#!/bin/sh\n'
        ..breaksOff = true;

      expect(await failedInstall(), isA<UpdateDownloadException>());
      expect(releases.downloads, 1);
    });

    test('a download folder that cannot be deleted does not hide the reason',
        () async {
      final hold = releases.hold = Completer<void>();
      final info = await UpdateService.checkForUpdate();
      final failed = expectLater(
          UpdateService.install(info), throwsA(isA<UpdateDownloadException>()));
      await waitFor('lần tải', () => releases.downloads == 1);
      lockFolder(folder);
      hold.complete();

      await failed;
      expect(events, isEmpty);
    });

    // Regression test: cửa sổ bị đóng giữa lần tải để lại thư mục của nó.
    test('deletes the folders of old downloads, and nothing else', () async {
      final file = p.basename(UpdateService.installedAppForTest!);
      fill(folder, {
        '.wsc-update-old/App.AppImage': 'part',
        '.wsc-update-stuck/in/App.AppImage': 'part',
        '.wsc-update-young/App.AppImage': 'part',
        '.wsc-update-file': 'mine',
        'wsc-update-other/file': 'mine',
        'target/file': 'mine',
      });
      Link(p.join(folder, '.wsc-update-link'))
          .createSync(p.join(folder, 'target'));
      void age(String name, String time) => expect(
          Process.runSync('touch', ['-h', '-d', time, p.join(folder, name)])
              .exitCode,
          0);
      for (final name in [
        '.wsc-update-old',
        '.wsc-update-stuck',
        '.wsc-update-file',
        'wsc-update-other',
        '.wsc-update-link',
        'target',
      ]) {
        age(name, '61 minutes ago');
      }
      age('.wsc-update-young', '55 minutes ago');
      // Một thư mục không xóa được cũng không chặn bản cập nhật.
      lockFolder(p.join(folder, '.wsc-update-stuck', 'in'));
      final before = snapshot(folder);

      await expectLater(
          UpdateService.install(await UpdateService.checkForUpdate()),
          throwsA(isA<UpdateDownloadException>()));

      expect(releases.downloads, 1);
      expect(before, contains(file));
      expect(
          snapshot(folder),
          before
            ..remove('.wsc-update-old')
            ..remove('.wsc-update-old/App.AppImage'));
    }, skip: !Platform.isLinux); // `touch -d` với thời gian tương đối là của GNU

    test('an app that is no longer there: throws, changes nothing', () async {
      UpdateService.installedAppForTest = p.join(folder, 'gone');

      expect(await failedInstall(), isA<FileSystemException>());
      expect(releases.downloads, 0);
    });
  });

  test('in its own process: replaces the app after every window is closed',
      () async {
    final root = await runWithFakeGh('update_install_main.dart',
        rows: 10,
        script: 'exit 1',
        environment: {'APPIMAGE': '/apps/Other.AppImage'});

    // Tiến trình của app đã kết thúc, giờ tới lượt script.
    for (final name in ['one', 'two']) {
      final started = File(p.join(root, '$name.started'));
      await waitFor('mở app $name', started.existsSync,
          limit: const Duration(seconds: 25));
      // Bản mới ghi thêm những gì nó thấy: cửa sổ còn mở, file của app cũ.
      expect(started.readAsStringSync(), 'new\n');
      expect(snapshot(p.join(root, name)).keys, ['App']);
    }
    expect(Link(p.join(root, 'link')).targetSync(), p.join(root, 'one', 'App'));
  },
      timeout: const Timeout(Duration(minutes: 3)),
      skip: !Platform.isLinux); // macOS cần một file zip có .app, Windows cần PowerShell
}
