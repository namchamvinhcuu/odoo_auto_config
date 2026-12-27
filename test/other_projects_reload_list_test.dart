// Regression test cho bug A18: cửa sổ khác lưu bất cứ gì (kể cả đổi giao diện) cũng
// làm Other Projects xóa hết badge git rồi chạy lại `git fetch` trong mọi repo. Và
// `deleteWorkspace` nuốt lỗi khi không xóa được thư mục.
//
// `loadBranchStatus` là bản giả ghi lại repo được đo, nên không có lệnh git nào
// chạy. Config nằm trong thư mục tạm, xem `support/redirect_config_io.dart`.

@Timeout(Duration(seconds: 20))
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/models/workspace_info.dart';
import 'package:odoo_auto_config/providers/other_projects_provider.dart';
import 'package:path/path.dart' as p;

import 'support/folders.dart';
import 'support/redirect_config_io.dart';

class _MeasuringNotifier extends OtherProjectsNotifier {
  final measured = <String>[];

  /// Mỗi lần đo cho ra một số khác, để thấy badge là của lần đo nào.
  var _count = 0;

  @override
  Future<void> loadBranchStatus(String path) async {
    measured.add(path);
    final n = ++_count;
    final now = state.requireValue;
    state = AsyncData(now.copyWith(
      branches: {...now.branches, path: 'branch$n'},
      changedCount: {...now.changedCount, path: n},
      behindCount: {...now.behindCount, path: n},
      aheadCount: {...now.aheadCount, path: n},
      hasUpstream: {...now.hasUpstream, path: true},
      unpublishedCount: {...now.unpublishedCount, path: n},
      fetchFailed: {...now.fetchFailed, path: true},
    ));
  }
}

void main() {
  late File config;
  late RedirectConfigIO io;
  late ProviderContainer container;

  _MeasuringNotifier notifier() =>
      container.read(otherProjectsProvider.notifier) as _MeasuringNotifier;

  Future<T> isolated<T>(Future<T> Function() body) =>
      IOOverrides.runWithIOOverrides(body, io);

  Map<String, Object> entry(String name) => {'name': name, 'path': '/w/$name'};

  Future<void> write(List<String> names) => config
      .writeAsString(jsonEncode({'workspaces': names.map(entry).toList()}));

  /// Số đo của mỗi repo, sau khi kiểm tra rằng cả bảy badge đều có đủ.
  Map<String, int> badges() {
    final state = container.read(otherProjectsProvider).requireValue;
    final counts = state.changedCount;
    expect(state.branches,
        {for (final e in counts.entries) e.key: 'branch${e.value}'});
    expect(state.behindCount, counts);
    expect(state.aheadCount, counts);
    expect(state.unpublishedCount, counts);
    expect(state.hasUpstream, {for (final path in counts.keys) path: true});
    expect(state.fetchFailed, {for (final path in counts.keys) path: true});
    return counts;
  }

  List<String> listed() => [
        for (final workspace
            in container.read(otherProjectsProvider).requireValue.workspaces)
          workspace.path,
      ];

  WorkspaceInfo workspace(String name) => WorkspaceInfo.fromJson(entry(name));

  setUp(() async {
    final temp = await Directory.systemTemp.createTemp('oac_reload_list_');
    addTearDown(() => temp.delete(recursive: true));
    config = File(p.join(temp.path, configFileName));
    io = RedirectConfigIO(temp.path)..checkRedirected();
    container = ProviderContainer(overrides: [
      otherProjectsProvider.overrideWith(_MeasuringNotifier.new),
    ]);
    addTearDown(container.dispose);

    await write(['a', 'b']);
    await isolated(() => container.read(otherProjectsProvider.future));
    await pumpEventQueue();
    expect(badges(), {'/w/a': 1, '/w/b': 2});
    notifier().measured.clear();
  });

  test('a change in another window keeps the badges and measures only new repos',
      () async {
    await write(['a', 'c']);

    await isolated(notifier().reloadList);
    await pumpEventQueue();

    expect(listed(), ['/w/a', '/w/c']);
    expect(notifier().measured, ['/w/c']);
    expect(badges(), {'/w/a': 1, '/w/c': 3});
  });

  test('a repo that comes back is measured again', () async {
    for (final names in [
      ['a'],
      ['a', 'b'],
    ]) {
      await write(names);
      await isolated(notifier().reloadList);
      await pumpEventQueue();
    }

    expect(notifier().measured, ['/w/b']);
    expect(badges(), {'/w/a': 1, '/w/b': 3});
  });

  for (final (name, change, measured, expected) in <(
    String,
    Future<void> Function(OtherProjectsNotifier),
    List<String>,
    Map<String, int>
  )>[
    (
      'toggleFavourite',
      (notifier) => notifier.toggleFavourite(workspace('a')),
      [],
      {'/w/a': 1, '/w/b': 2},
    ),
    (
      'addWorkspace',
      (notifier) => notifier.addWorkspace(workspace('c')),
      ['/w/c'],
      {'/w/a': 1, '/w/b': 2, '/w/c': 3},
    ),
    (
      'deleteWorkspace',
      (notifier) => notifier.deleteWorkspace(workspace('a')),
      [],
      {'/w/b': 2},
    ),
  ]) {
    test('$name leaves the badges of the other repos alone', () async {
      await isolated(() => change(notifier()));
      await pumpEventQueue();

      expect(notifier().measured, measured);
      expect(badges(), expected);
    });
  }

  for (final fails in [false, true]) {
    test(
        'deleting a workspace with its files '
        '${fails ? 'reports a folder that cannot be deleted' : 'works'}',
        () async {
      final path = p.join(io.tempDir, 'repo');
      fill(path, {'src/main.py': 'work'});
      if (fails) lockFolder(p.join(path, 'src'));
      final repo = {'name': 'repo', 'path': path};
      await config.writeAsString(jsonEncode({
        'workspaces': [repo, entry('b')],
      }));

      final result = await isolated(() => notifier()
          .deleteWorkspace(WorkspaceInfo.fromJson(repo), deleteFiles: true));
      await pumpEventQueue();

      expect(result.warning, isNull);
      expect(result.error, fails ? contains(path) : isNull);
      expect(Directory(path).existsSync(), fails);
      expect(listed(), ['/w/b']);
    });
  }

  test('reload measures every repo again', () async {
    await isolated(notifier().reload);
    await pumpEventQueue();

    expect(notifier().measured, ['/w/a', '/w/b']);
    expect(badges(), {'/w/a': 3, '/w/b': 4});
  });
}
