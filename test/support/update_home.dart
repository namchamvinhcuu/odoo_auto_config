// Mở `HomeScreen` với `updateProvider` thật, cho các test cập nhật. Gọi sau khi config
// và `FakeReleases` đã được đặt.

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/l10n/app_localizations.dart';
import 'package:odoo_auto_config/main.dart' as app;
import 'package:odoo_auto_config/providers/docker_status_provider.dart';
import 'package:odoo_auto_config/providers/locale_provider.dart';
import 'package:path/path.dart' as p;

class _NoDocker extends DockerStatusNotifier {
  @override
  DockerStatus build() => const DockerStatus();
}

class _Locale extends LocaleNotifier {
  _Locale(this.locale);

  final Locale locale;

  @override
  Locale? build() => locale;
}

final l10n = lookupAppLocalizations(const Locale('en'));

bool shows(String text) => find.textContaining(text).evaluate().isNotEmpty;

Future<void> openHome(WidgetTester tester,
    {Locale locale = const Locale('en'),
    Size size = const Size(1600, 1000),
    bool asksDocker = false,
    List<Override> overrides = const []}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      if (!asksDocker) dockerStatusProvider.overrideWith(_NoDocker.new),
      localeProvider.overrideWith(() => _Locale(locale)),
      ...overrides,
    ],
    child: const app.OdooAutoConfigApp(),
  ));
  await tester.pump();
}

/// `curl` và file là I/O thật, nên xen kẽ I/O với các lần vẽ cho tới khi [done].
Future<void> settle(
    WidgetTester tester, String what, bool Function() done) async {
  for (var i = 0; i < 1000; i++) {
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)));
    await tester.pump(const Duration(milliseconds: 20));
    if (done()) return;
  }
  fail('Chờ quá lâu: $what');
}

/// Có đủ thời gian cho một việc không được phép xảy ra.
Future<void> settleABit(WidgetTester tester) async {
  final elapsed = Stopwatch()..start();
  await settle(tester, 'một lúc', () => elapsed.elapsedMilliseconds > 400);
}

/// Nút có chữ [text], bấm được hay không.
bool enabled(WidgetTester tester, String text) => tester
    .widget<ButtonStyleButton>(find.ancestor(
        of: find.text(text),
        matching: find.byWidgetPredicate((w) => w is ButtonStyleButton)))
    .enabled;

/// Một chương trình đang chạy có tên [name], đặt trong [folder]: `sh` dưới tên khác,
/// chạy [script] hoặc chờ cho tới hết test.
Future<Process> startProgram(String folder, String name,
    [String script = 'read -r line', List<String> args = const []]) async {
  Directory(folder).createSync(recursive: true);
  final link = p.join(folder, name);
  if (!FileSystemEntity.isLinkSync(link)) Link(link).createSync('/bin/sh');
  final process = await Process.start(link, ['-c', script, ...args]);
  addTearDown(() => process.kill(ProcessSignal.sigkill));
  return process;
}

/// Path của thư mục tạm, xóa khi hết test.
String tempFolder(String prefix) {
  final created = Directory.systemTemp.createTempSync(prefix);
  addTearDown(() => created.deleteSync(recursive: true));
  return created.resolveSymbolicLinksSync();
}
