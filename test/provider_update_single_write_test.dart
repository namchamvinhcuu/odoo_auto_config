// Regression test cho bug: sửa project/workspace là xóa rồi thêm lại bằng hai lần
// ghi, nên lần ghi thứ hai lỗi thì mục đó biến mất khỏi config.
//
// Provider và `StorageService` đều là bản thật, chạy trên file thật trong thư mục
// tạm, xem `support/redirect_config_io.dart`. Các project không tồn tại trên đĩa
// nên không có lệnh git nào chạy.

@Timeout(Duration(seconds: 20))
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/models/project_info.dart';
import 'package:odoo_auto_config/models/workspace_info.dart';
import 'package:odoo_auto_config/providers/odoo_projects_provider.dart';
import 'package:odoo_auto_config/providers/other_projects_provider.dart';
import 'package:path/path.dart' as p;

import 'support/redirect_config_io.dart';

typedef _Item = ({String path, int port, bool favourite});

void main() {
  late Directory temp;
  late File config;
  late RedirectConfigIO io;
  late ProviderContainer container;
  late int writes;

  /// Lần ghi có chứa chuỗi này thì lỗi.
  String? failingText;

  late _Item demo;
  late _Item other;

  Future<T> isolated<T>(Future<T> Function() body) =>
      IOOverrides.runWithIOOverrides(body, io);

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('oac_single_write_');
    addTearDown(() => temp.delete(recursive: true));
    config = File(p.join(temp.path, configFileName));
    demo = (path: p.join(temp.path, 'demo'), port: 3000, favourite: false);
    other = (path: p.join(temp.path, 'other'), port: 4000, favourite: false);
    writes = 0;
    failingText = null;
    io = RedirectConfigIO(temp.path)..checkRedirected();
    io.wrapWrites = (real) => ObservedFile(real, onWrite: (_, contents) async {
          if (failingText case final text? when contents.contains(text)) {
            throw const FileSystemException('disk full');
          }
          writes++;
        });
    container = ProviderContainer();
    addTearDown(container.dispose);
  });

  ProjectInfo project(_Item item) => ProjectInfo(
        name: p.basename(item.path),
        path: item.path,
        description: '',
        httpPort: item.port,
        longpollingPort: 8072,
        createdAt: '2026-01-01',
        favourite: item.favourite,
      );

  WorkspaceInfo workspace(_Item item) => WorkspaceInfo(
        name: p.basename(item.path),
        path: item.path,
        type: 'React',
        description: '',
        createdAt: '2026-01-01',
        port: item.port,
        favourite: item.favourite,
      );

  for (final (name, key, toJson, portKey, load, update, toggle) in <(
    String,
    String,
    Map<String, dynamic> Function(_Item),
    String,
    Future<void> Function(),
    Future<void> Function(_Item old, _Item updated),
    Future<void> Function(_Item),
  )>[
    (
      'OdooProjectsNotifier',
      'projects',
      (item) => project(item).toJson(),
      'httpPort',
      () => container.read(odooProjectsProvider.future),
      (old, updated) => container
          .read(odooProjectsProvider.notifier)
          .updateProject(project(old), project(updated)),
      (item) => container
          .read(odooProjectsProvider.notifier)
          .toggleFavourite(project(item)),
    ),
    (
      'OtherProjectsNotifier',
      'workspaces',
      (item) => workspace(item).toJson(),
      'port',
      () => container.read(otherProjectsProvider.future),
      (old, updated) => container
          .read(otherProjectsProvider.notifier)
          .updateWorkspace(workspace(old), workspace(updated)),
      (item) => container
          .read(otherProjectsProvider.notifier)
          .toggleFavourite(workspace(item)),
    ),
  ]) {
    group(name, () {
      late String before;

      setUp(() async {
        before = jsonEncode({
          key: [toJson(demo), toJson(other)],
        });
        await config.writeAsString(before);
        await isolated(load);
      });

      Future<void> expectSaved(List<_Item> expected) async {
        final json = jsonDecode(await config.readAsString()) as Map;
        expect([
          for (final item in json[key] as List)
            (
              path: item['path'] as String,
              port: item[portKey] as int,
              favourite: item['favourite'] as bool,
            ),
        ], unorderedEquals(expected));
      }

      test('update replaces the entry in one write', () async {
        final updated = (path: demo.path, port: 3111, favourite: false);

        await isolated(() => update(demo, updated));

        await expectSaved([updated, other]);
        expect(writes, 1);
      });

      test('toggleFavourite replaces the entry in one write', () async {
        await isolated(() => toggle(demo));

        await expectSaved(
            [(path: demo.path, port: 3000, favourite: true), other]);
        expect(writes, 1);
      });

      test('a failed write keeps the old entry', () async {
        failingText = demo.path;

        for (final change in [
          () => update(demo, (path: demo.path, port: 3111, favourite: false)),
          () => toggle(demo),
        ]) {
          await expectLater(
              isolated(change), throwsA(isA<FileSystemException>()));
          expect(await config.readAsString(), before);
        }
      });

      test('a changed path replaces the old entry', () async {
        final moved =
            (path: p.join(temp.path, 'moved'), port: 3000, favourite: false);

        await isolated(() => update(demo, moved));

        await expectSaved([moved, other]);
      });

      test('a changed path whose write fails keeps the old entry', () async {
        final moved =
            (path: p.join(temp.path, 'moved'), port: 3000, favourite: false);
        failingText = moved.path;

        await expectLater(isolated(() => update(demo, moved)),
            throwsA(isA<FileSystemException>()));

        expect(await config.readAsString(), before);
      });
    });
  }
}
