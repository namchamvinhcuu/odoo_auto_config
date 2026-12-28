// `otherProjectsProvider` đọc config lúc dựng, rồi chạy `git fetch` trong mọi
// workspace có trong đó. Dựng nó mà không chuyển hướng config là chạm vào config
// và repo thật của người dùng.

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/providers/other_projects_provider.dart';

import 'redirect_config_io.dart';

/// Dựng `otherProjectsProvider` của [container] trên một config chưa tồn tại,
/// nên danh sách workspace rỗng.
Future<void> buildEmptyOtherProjects(ProviderContainer container) async {
  final temp = await Directory.systemTemp.createTemp('oac_other_projects_');
  addTearDown(() => temp.delete(recursive: true));
  final io = RedirectConfigIO(temp.path)..checkRedirected();
  final state = await IOOverrides.runWithIOOverrides(
      () => container.read(otherProjectsProvider.future), io);
  expect(state.workspaces, isEmpty);
}
