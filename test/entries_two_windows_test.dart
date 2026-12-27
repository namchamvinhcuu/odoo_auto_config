// Regression test cho bug A2/A4: mỗi cửa sổ lưu lại cả mục mà nó đang giữ, nên một
// cú bấm ở cửa sổ cũ xóa mất liên kết nginx/database mà cửa sổ kia vừa lưu, và đưa
// mục đã xóa trở lại danh sách.
//
// Hai `ProviderContainer` là hai cửa sổ, dùng chung một file thật trong thư mục
// tạm, xem `support/redirect_config_io.dart`. Các project không có trên đĩa nên
// không có lệnh git nào chạy; mọi lệnh của `NginxService` là bản giả.

@Timeout(Duration(seconds: 20))
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/models/command_result.dart';
import 'package:odoo_auto_config/models/profile.dart';
import 'package:odoo_auto_config/models/project_info.dart';
import 'package:odoo_auto_config/models/venv_info.dart';
import 'package:odoo_auto_config/models/workspace_info.dart';
import 'package:odoo_auto_config/providers/odoo_projects_provider.dart';
import 'package:odoo_auto_config/providers/other_projects_provider.dart';
import 'package:odoo_auto_config/providers/profile_provider.dart';
import 'package:odoo_auto_config/providers/venv_provider.dart';
import 'package:odoo_auto_config/services/nginx_service.dart';
import 'package:odoo_auto_config/services/storage_service.dart';
import 'package:odoo_auto_config/templates/nginx_templates.dart';
import 'package:path/path.dart' as p;

import 'support/mapped_config_io.dart';
import 'support/redirect_config_io.dart';

typedef _Json = Map<String, dynamic>;
typedef _Window = ProviderContainer;

/// Một thao tác trên mục ở `path`, như cửa sổ đó đang thấy nó.
typedef _Action = Future<PatchResult> Function(_Window window, String path);

/// Danh sách project hoặc workspace.
typedef _Section = ({
  String key,
  _Json Function(String path) entry,
  Future<Object?> Function(_Window) open,
  List<_Json> Function(_Window) shown,

  /// Thao tác của cửa sổ kia, và những khóa nó đổi.
  (_Action, _Json) otherChange,

  /// Các thao tác của cửa sổ cũ, và những khóa chúng đổi.
  Map<String, (_Action, _Json)> changes,
  _Action saveUnchanged,
  _Action Function(String newPath) move,
  _Action Function(String? subdomain) setNginx,
  _Action add,
  Future<({NginxRemoval? nginx, String? error})> Function(_Window, String path)
      delete,
});

ProjectInfo _project(_Window window, String path) => window
    .read(odooProjectsProvider)
    .requireValue
    .projects
    .firstWhere((project) => project.path == path);

WorkspaceInfo _workspace(_Window window, String path) => window
    .read(otherProjectsProvider)
    .requireValue
    .workspaces
    .firstWhere((workspace) => workspace.path == path);

_Action _updateProject(ProjectInfo Function(ProjectInfo) change) =>
    (window, path) {
      final shown = _project(window, path);
      return window
          .read(odooProjectsProvider.notifier)
          .updateProject(shown, change(shown));
    };

_Action _updateWorkspace(WorkspaceInfo Function(WorkspaceInfo) change) =>
    (window, path) {
      final shown = _workspace(window, path);
      return window
          .read(otherProjectsProvider.notifier)
          .updateWorkspace(shown, change(shown));
    };

ProjectInfo _newProject(String path) => ProjectInfo(
      name: p.basename(path),
      path: path,
      description: '',
      httpPort: 8069,
      longpollingPort: 8072,
      createdAt: '2026-01-01',
    );

WorkspaceInfo _newWorkspace(String path) => WorkspaceInfo(
      name: p.basename(path),
      path: path,
      type: 'React',
      description: '',
      createdAt: '2026-01-01',
      port: 3000,
    );

final _Section _projects = (
  key: 'projects',
  entry: (path) => _newProject(path).toJson(),
  open: (window) => window.read(odooProjectsProvider.future),
  shown: (window) => [
        for (final project
            in window.read(odooProjectsProvider).requireValue.projects)
          project.toJson(),
      ],
  otherChange: (
    _updateProject((project) => project.copyWith(
          longpollingPort: 8500,
          nginxSubdomain: () => 'second',
          dbName: () => 'second_db',
        )),
    {'longpollingPort': 8500, 'nginxSubdomain': 'second', 'dbName': 'second_db'},
  ),
  changes: {
    'favourite': (
      (window, path) => window
          .read(odooProjectsProvider.notifier)
          .toggleFavourite(_project(window, path)),
      {'favourite': true},
    ),
    'edit': (
      _updateProject((project) => ProjectInfo.fromJson({
            ...project.toJson(),
            'name': 'renamed',
            'description': 'new',
            'httpPort': 8169,
          })),
      {'name': 'renamed', 'description': 'new', 'httpPort': 8169},
    ),
    'nginx setup': (
      _updateProject(
          (project) => project.copyWith(nginxSubdomain: () => 'mine')),
      {'nginxSubdomain': 'mine'},
    ),
    'nginx removal': (
      _updateProject((project) => project.copyWith(nginxSubdomain: () => null)),
      {'nginxSubdomain': null},
    ),
    'database': (
      _updateProject((project) => project.copyWith(dbName: () => 'my_db')),
      {'dbName': 'my_db'},
    ),
  },
  saveUnchanged: _updateProject((project) => project),
  move: (newPath) => _updateProject((project) =>
      ProjectInfo.fromJson({...project.toJson(), 'path': newPath})),
  setNginx: (subdomain) => _updateProject(
      (project) => project.copyWith(nginxSubdomain: () => subdomain)),
  add: (window, path) => window
      .read(odooProjectsProvider.notifier)
      .addProject(_newProject(path)),
  delete: (window, path) => window
      .read(odooProjectsProvider.notifier)
      .deleteProject(_project(window, path)),
);

final _Section _workspaces = (
  key: 'workspaces',
  entry: (path) => _newWorkspace(path).toJson(),
  open: (window) => window.read(otherProjectsProvider.future),
  shown: (window) => [
        for (final workspace
            in window.read(otherProjectsProvider).requireValue.workspaces)
          workspace.toJson(),
      ],
  otherChange: (
    _updateWorkspace((workspace) =>
        workspace.copyWith(port: 3500, nginxSubdomain: () => 'second')),
    {'port': 3500, 'nginxSubdomain': 'second'},
  ),
  changes: {
    'favourite': (
      (window, path) => window
          .read(otherProjectsProvider.notifier)
          .toggleFavourite(_workspace(window, path)),
      {'favourite': true},
    ),
    'edit': (
      _updateWorkspace((workspace) => WorkspaceInfo.fromJson({
            ...workspace.toJson(),
            'name': 'renamed',
            'type': 'Go',
          })),
      {'name': 'renamed', 'type': 'Go'},
    ),
    'nginx setup': (
      _updateWorkspace(
          (workspace) => workspace.copyWith(nginxSubdomain: () => 'mine')),
      {'nginxSubdomain': 'mine'},
    ),
    'nginx removal': (
      _updateWorkspace(
          (workspace) => workspace.copyWith(nginxSubdomain: () => null)),
      {'nginxSubdomain': null},
    ),
  },
  saveUnchanged: _updateWorkspace((workspace) => workspace),
  move: (newPath) => _updateWorkspace((workspace) =>
      WorkspaceInfo.fromJson({...workspace.toJson(), 'path': newPath})),
  setNginx: (subdomain) => _updateWorkspace(
      (workspace) => workspace.copyWith(nginxSubdomain: () => subdomain)),
  add: (window, path) => window
      .read(otherProjectsProvider.notifier)
      .addWorkspace(_newWorkspace(path)),
  delete: (window, path) => window
      .read(otherProjectsProvider.notifier)
      .deleteWorkspace(_workspace(window, path)),
);

void main() {
  const unknown = {
    'unknown': {'a': 1},
  };

  late Directory temp;
  late File config;
  late MappedConfigIO io;
  late _Window other;
  late _Window stale;
  late List<List<String>> commands;
  late _Json settings;

  Future<T> isolated<T>(Future<T> Function() body) =>
      IOOverrides.runWithIOOverrides(body, io);

  _Window openWindow() {
    final window = ProviderContainer();
    addTearDown(window.dispose);
    return window;
  }

  Future<void> write(String key, List<_Json> entries) =>
      config.writeAsString(jsonEncode({
        'settings': settings,
        key: entries,
        'unknownSection': [1],
      }));

  Future<void> expectSaved(String key, List<_Json> entries) async =>
      expect(jsonDecode(await config.readAsString()), {
        'settings': settings,
        key: entries,
        'unknownSection': [1],
      });

  setUp(() async {
    final created = await Directory.systemTemp.createTemp('oac_entries_');
    temp = Directory(await created.resolveSymbolicLinks());
    addTearDown(() => temp.delete(recursive: true));
    config = File(p.join(temp.path, configFileName));
    final confDir = Directory(p.join(temp.path, 'conf.d'))..createSync();
    for (final name in ['first', 'second']) {
      // Đúng nội dung app tự ghi, nên gỡ thì conf bị xóa hẳn.
      File(p.join(confDir.path, '$name.conf')).writeAsStringSync(
          NginxTemplates.genericConf(domain: '$name.x.test', port: 3000));
    }
    File(p.join(temp.path, 'hosts')).writeAsStringSync('127.0.0.1 localhost\n');
    settings = {
      'nginx': {
        'confDir': confDir.path,
        'domainSuffix': '.x.test',
        'containerName': 'nginx-test',
      },
    };
    io = MappedConfigIO(temp.path, nginxSystemFiles)..checkRedirected();
    commands = [];
    final original = NginxService.runCommand;
    addTearDown(() => NginxService.runCommand = original);
    NginxService.runCommand = (_, args) async {
      commands.add(args);
      return const CommandResult(exitCode: 0, stdout: '', stderr: '');
    };
    // Báo cáo config hỏng là static, nên không được rơi sang test sau.
    addTearDown(StorageService.resetUnreadableConfig);
    other = openWindow();
    stale = openWindow();
  });

  Set<String> confFiles() => {
        for (final file in Directory(p.join(temp.path, 'conf.d')).listSync())
          p.basename(file.path),
      };

  for (final section in [_projects, _workspaces]) {
    group('${section.key}:', () {
      late String demo;
      late String plain;
      late String fresh;
      late _Json demoEntry;
      late _Json plainEntry;

      /// [json] như cửa sổ hiện nó: không có khóa app không biết.
      _Json known(_Json json) => {...json}..remove('unknown');

      /// File có đúng [entries], và cửa sổ cũ cũng hiện đúng chúng.
      Future<void> expectSavedAndShown(List<_Json> entries) async {
        await expectSaved(section.key, entries);
        expect(section.shown(stale), unorderedEquals(entries.map(known)));
      }

      Future<void> inOtherWindow(_Action action, String path) async => expect(
          await isolated(() => action(other, path)), PatchResult.patched);

      setUp(() async {
        demo = p.join(temp.path, 'demo');
        plain = p.join(temp.path, 'plain');
        fresh = p.join(temp.path, 'fresh');
        demoEntry = {
          ...section.entry(demo),
          'nginxSubdomain': 'first',
          ...unknown,
        };
        plainEntry = {...section.entry(plain), ...unknown};
        await write(section.key, [demoEntry, plainEntry]);
        await isolated(() => section.open(other));
        await isolated(() => section.open(stale));
      });

      for (final MapEntry(key: name, value: (action, changed))
          in section.changes.entries) {
        test('$name in a stale window keeps what the other window saved',
            () async {
          final (otherAction, otherChanged) = section.otherChange;
          await inOtherWindow(otherAction, demo);

          final result = await isolated(() => action(stale, demo));

          await expectSavedAndShown([
            {...demoEntry, ...otherChanged, ...changed},
            plainEntry,
          ]);
          expect(result, PatchResult.patched);
        });

        test('$name of an entry the other window removed does not bring it back',
            () async {
          await isolated(() => section.delete(other, demo));
          final before = await config.readAsString();

          final result = await isolated(() => action(stale, demo));

          expect(await config.readAsString(), before);
          await expectSavedAndShown([plainEntry]);
          expect(result, PatchResult.missing);
        });
      }

      test('saving without a change writes nothing', () async {
        final before = await config.readAsString();

        final result = await isolated(() => section.saveUnchanged(stale, demo));

        expect(await config.readAsString(), before);
        expect(result, PatchResult.patched);
      });

      test('a value of the wrong type is kept until it is edited', () async {
        final odd = {...plainEntry, 'createdAt': 5, 'httpPort': '1', 'port': '1'};
        await write(section.key, [odd]);
        final window = openWindow();
        await isolated(() => section.open(window));
        final (favourite, changed) = section.changes['favourite']!;

        await isolated(() => favourite(window, plain));

        await expectSaved(section.key, [
          {...odd, ...changed},
        ]);
      });

      // Model đọc path này thành '123', nên storage cũng phải tìm nó như vậy.
      test('an entry whose path is a number can be changed and deleted',
          () async {
        final odd = {...section.entry('123'), 'path': 123, ...unknown};
        await write(section.key, [odd, plainEntry]);
        final window = openWindow();
        await isolated(() => section.open(window));
        Future<PatchResult> run(_Action action, String path) =>
            isolated(() => action(window, path));

        final saved = {...odd};
        for (final name in ['favourite', 'edit']) {
          final (action, changed) = section.changes[name]!;
          expect(await run(action, '123'), PatchResult.patched, reason: name);
          saved.addAll(changed);
          await expectSaved(section.key, [saved, plainEntry]);
        }
        expect(await run(section.add, '123'), PatchResult.conflict);
        expect(await run(section.move('123'), plain), PatchResult.conflict);
        await expectSaved(section.key, [saved, plainEntry]);

        await isolated(() => section.delete(window, '123'));
        await expectSaved(section.key, [plainEntry]);
      });

      // Các mục thiếu path đều hiện với path trống, nên không phân biệt được.
      test('entries without a path are never changed or deleted', () async {
        final entries = [
          {...section.entry('')..remove('path'), 'name': 'one'},
          {...section.entry('')..remove('path'), 'name': 'two', ...unknown},
          plainEntry,
        ];
        await write(section.key, entries);
        final window = openWindow();
        await isolated(() => section.open(window));
        final (favourite, _) = section.changes['favourite']!;

        expect(await isolated(() => favourite(window, '')), PatchResult.missing);
        await expectSaved(section.key, entries);

        await isolated(() => section.delete(window, ''));
        await expectSaved(section.key, entries);
      });

      test('deleting an entry without a path keeps the nginx of another one',
          () async {
        final entries = [
          {
            ...section.entry('')..remove('path'),
            'name': 'one',
            'nginxSubdomain': 'first',
          },
          {...section.entry('')..remove('path'), 'name': 'two'},
        ];
        await write(section.key, entries);
        final window = openWindow();
        await isolated(() => section.open(window));

        final result = await isolated(() => section.key == 'projects'
            ? window.read(odooProjectsProvider.notifier).deleteProject(window
                .read(odooProjectsProvider)
                .requireValue
                .projects
                .singleWhere((project) => project.name == 'two'))
            : window.read(otherProjectsProvider.notifier).deleteWorkspace(window
                .read(otherProjectsProvider)
                .requireValue
                .workspaces
                .singleWhere((workspace) => workspace.name == 'two')));

        expect(confFiles(), {'first.conf', 'second.conf'});
        expect(commands, isEmpty);
        await expectSaved(section.key, entries);
        expect(result, (nginx: null, error: null));
      });

      // Cửa sổ cũ chưa biết `fresh` đã có trong danh sách.
      for (final (name, action) in [
        ('moving an entry to', section.move),
        ('adding', (String path) => section.add),
      ]) {
        test('$name a folder the other window added is refused', () async {
          await inOtherWindow(section.add, fresh);
          await inOtherWindow(section.setNginx('second'), fresh);
          final before = await config.readAsString();

          final target = name == 'adding' ? fresh : demo;
          final result = await isolated(() => action(fresh)(stale, target));

          expect(await config.readAsString(), before);
          await expectSavedAndShown([
            demoEntry,
            plainEntry,
            {...section.entry(fresh), 'nginxSubdomain': 'second'},
          ]);
          expect(result, PatchResult.conflict);
        });
      }

      test('moving an entry to a free folder keeps its other fields', () async {
        final (otherAction, otherChanged) = section.otherChange;
        await inOtherWindow(otherAction, demo);

        final result =
            await isolated(() => section.move(fresh)(stale, demo));

        await expectSavedAndShown([
          {...demoEntry, ...otherChanged, 'path': fresh},
          plainEntry,
        ]);
        expect(result, PatchResult.patched);
      });

      group('delete', () {
        test('removes the nginx conf the other window linked', () async {
          await inOtherWindow(section.setNginx('second'), demo);

          final result = await isolated(() => section.delete(stale, demo));

          expect(confFiles(), {'first.conf'});
          expect(commands, hasLength(1));
          expect(commands.single, containsAllInOrder(['nginx-test', 'reload']));
          await expectSavedAndShown([plainEntry]);
          expect(result, (
            nginx: (
              domain: 'second.x.test',
              warning: null,
              shared: false,
              keptAs: null,
            ),
            error: null,
          ));
        });

        test('leaves nginx alone when the other window unlinked it', () async {
          await inOtherWindow(section.setNginx(null), demo);

          final result = await isolated(() => section.delete(stale, demo));

          expect(confFiles(), {'first.conf', 'second.conf'});
          expect(commands, isEmpty);
          await expectSavedAndShown([plainEntry]);
          expect(result, (nginx: null, error: null));
        });

        test('leaves nginx alone when the other window removed the entry',
            () async {
          await write(section.key, [plainEntry]);

          final result = await isolated(() => section.delete(stale, demo));

          expect(confFiles(), {'first.conf', 'second.conf'});
          expect(commands, isEmpty);
          await expectSavedAndShown([plainEntry]);
          expect(result, (nginx: null, error: null));
        });

        // Config hỏng đọc ra danh sách trống; đó không phải là "đã gỡ nginx".
        test('says that nginx was not removed when the config is unreadable',
            () async {
          await config.writeAsString('{ hỏng');

          final result = await isolated(() => section.delete(stale, demo));

          expect(confFiles(), {'first.conf', 'second.conf'});
          expect(result.nginx, isNull);
          expect(result.error, contains('Nginx settings not configured'));
        });

        test('follows the file again once the bad config was moved aside',
            () async {
          StorageService.unreadableConfig.value =
              (path: '${config.path}.corrupt-1', movedAside: true);
          await inOtherWindow(section.setNginx(null), demo);

          final result = await isolated(() => section.delete(stale, demo));

          expect(confFiles(), {'first.conf', 'second.conf'});
          expect(result, (nginx: null, error: null));
        });
      });
    });
  }

  group('profiles:', () {
    final one = {
      ...const Profile(
              id: '1', name: 'one', venvPath: '/v/1', odooBinPath: '/o/1')
          .toJson(),
      ...unknown,
    };
    final two = {
      ...const Profile(
              id: '2', name: 'two', venvPath: '/v/2', odooBinPath: '/o/2')
          .toJson(),
      ...unknown,
    };

    Profile shown(_Window window) => window
        .read(profileProvider)
        .requireValue
        .profiles
        .singleWhere((profile) => profile.id == '1');

    Future<PatchResult> update(_Window window, _Json changes) {
      final old = shown(window);
      return isolated(() => window
          .read(profileProvider.notifier)
          .updateProfile(old, Profile.fromJson({...old.toJson(), ...changes})));
    }

    setUp(() async {
      await write('profiles', [one, two]);
      for (final window in [other, stale]) {
        await isolated(() => window.read(profileProvider.future));
      }
    });

    test('an edit in a stale window keeps what the other window saved',
        () async {
      await update(other, {'dbPassword': 'new', 'dbPort': 5433});

      final result =
          await update(stale, {'name': 'renamed', 'createAddons': false});

      final saved = {
        ...one,
        'dbPassword': 'new',
        'dbPort': 5433,
        'name': 'renamed',
        'createAddons': false,
      };
      await expectSaved('profiles', [saved, two]);
      expect(shown(stale).toJson(), {...saved}..remove('unknown'));
      expect(result, PatchResult.patched);
    });

    test('an edit of a profile the other window removed does not bring it back',
        () async {
      await isolated(() => other.read(profileProvider.notifier).remove('1'));
      final before = await config.readAsString();

      final result = await update(stale, {'name': 'renamed'});

      expect(await config.readAsString(), before);
      expect(
          stale.read(profileProvider).requireValue.profiles.map((p) => p.id),
          ['2']);
      expect(result, PatchResult.missing);
    });

    test('a profile whose id is a number can be edited and deleted', () async {
      await write('profiles', [
        {...one, 'id': 1},
        two,
      ]);
      await isolated(() => stale.read(profileProvider.notifier).refresh());

      expect(await update(stale, {'name': 'renamed'}), PatchResult.patched);
      await expectSaved('profiles', [
        {...one, 'id': 1, 'name': 'renamed'},
        two,
      ]);

      await isolated(() => stale.read(profileProvider.notifier).remove('1'));
      await expectSaved('profiles', [two]);
    });
  });

  test('profiles without an id are never changed or deleted', () async {
    final entries = [
      for (final name in ['one', 'two']) {'name': name, ...unknown},
    ];
    await write('profiles', entries);
    final first =
        (await isolated(() => stale.read(profileProvider.future))).profiles.first;
    final notifier = stale.read(profileProvider.notifier);

    expect(
        await isolated(() => notifier.updateProfile(first,
            Profile.fromJson({...first.toJson(), 'name': 'renamed'}))),
        PatchResult.missing);
    await expectSaved('profiles', entries);

    await isolated(() => notifier.remove(first.id));
    await expectSaved('profiles', entries);
  });

  group('venvs:', () {
    late String path;
    late _Json entry;

    VenvNotifier venvs(_Window window) => window.read(venvProvider.notifier);
    Map<String, String> labels(_Window window) => {
          for (final venv
              in window.read(venvProvider).requireValue.registeredVenvs)
            venv.path: venv.label,
        };

    setUp(() async {
      // Không có Python ở đây, nên không có lệnh nào chạy.
      path = p.join(temp.path, 'venv');
      entry = {
        ...VenvInfo(
                path: path,
                pythonVersion: '3.12.1',
                pipVersion: '24',
                isValid: true,
                label: 'mine')
            .toJson(),
        ...unknown,
      };
      await write('registered_venvs', [entry]);
      for (final window in [other, stale]) {
        await isolated(() => window.read(venvProvider.future));
      }
    });

    test('renaming changes only the label', () async {
      final result = await isolated(() => venvs(stale).rename(path, 'new'));

      await expectSaved('registered_venvs', [
        {...entry, 'label': 'new'},
      ]);
      expect(labels(stale), {path: 'new'});
      expect(result, PatchResult.patched);
    });

    test('a venv whose path is a number can be renamed and removed', () async {
      final odd = {...entry, 'path': 123};
      await write('registered_venvs', [odd, entry]);

      expect(
          await isolated(() => StorageService.patchEntry(
              'registered_venvs', '123', {'label': 'new'})),
          PatchResult.patched);
      await expectSaved('registered_venvs', [
        {...odd, 'label': 'new'},
        entry,
      ]);

      await isolated(() => StorageService.removeRegisteredVenv('123'));
      await expectSaved('registered_venvs', [entry]);
    });

    test('venvs without a path are never renamed or removed', () async {
      final entries = [
        for (final label in ['one', 'two'])
          {...entry, 'label': label}..remove('path'),
      ];
      await write('registered_venvs', entries);

      // Nạp danh sách sẽ tìm python bên ngoài thư mục tạm, nên gọi thẳng storage.
      expect(
          await isolated(() => StorageService.patchEntry(
              'registered_venvs', '', {'label': 'new'})),
          PatchResult.missing);
      await isolated(() => StorageService.removeRegisteredVenv(''));

      await expectSaved('registered_venvs', entries);
    });

    test('renaming one the other window removed does not bring it back',
        () async {
      await isolated(() => venvs(other).remove(path));
      final before = await config.readAsString();

      final result = await isolated(() => venvs(stale).rename(path, 'new'));

      expect(await config.readAsString(), before);
      expect(labels(stale), isEmpty);
      expect(result, PatchResult.missing);
    });

    test('registering a listed one keeps the label the other window gave it',
        () async {
      await isolated(() => venvs(other).rename(path, 'theirs'));
      final before = await config.readAsString();

      // Như quét thư mục: không có nhãn.
      await isolated(() => venvs(stale)
          .register(VenvInfo(path: path, pythonVersion: '', isValid: true)));

      expect(await config.readAsString(), before);
      expect(labels(stale), {path: 'theirs'});
    });

    test('registering a new one keeps those of the other window', () async {
      final theirs = p.join(temp.path, 'theirs');
      final added = p.join(temp.path, 'added');
      for (final (window, path) in [(other, theirs), (stale, added)]) {
        await isolated(() => venvs(window).register(VenvInfo(
            path: path, pythonVersion: '', isValid: true, label: 'new')));
      }

      expect(labels(stale), {path: 'mine', theirs: 'new', added: 'new'});
    });
  });
}
