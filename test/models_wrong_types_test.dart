// Regression test cho bug A19: một giá trị sai kiểu trong config (port viết thành
// chữ sau khi sửa tay) làm phép ép kiểu ném lỗi và che mất cả danh sách. Nay mỗi
// trường tự đọc được giá trị của nó hoặc dùng mặc định, và không ảnh hưởng trường
// khác.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/models/json_values.dart';
import 'package:odoo_auto_config/models/profile.dart';
import 'package:odoo_auto_config/models/project_info.dart';
import 'package:odoo_auto_config/models/venv_info.dart';
import 'package:odoo_auto_config/models/workspace_info.dart';
import 'package:odoo_auto_config/services/nginx_service.dart';
import 'package:odoo_auto_config/services/storage_service.dart';
import 'package:path/path.dart' as p;

import 'support/redirect_config_io.dart';

void main() {
  test('intOf', () {
    for (final (value, expected) in <(Object?, int?)>[
      (8069, 8069),
      (8069.0, 8069),
      (8069.9, 8069),
      (double.infinity, null),
      (double.nan, null),
      ('8069', 8069),
      (' 8069\n', 8069),
      ('-1', -1),
      ('8069.5', null),
      ('', null),
      ('abc', null),
      (true, null),
      ([8069], null),
      (null, null),
    ]) {
      expect(intOf(value), expected, reason: '$value');
    }
  });

  test('boolOf', () {
    for (final (value, expected) in <(Object?, bool?)>[
      (true, true),
      (false, false),
      ('true', true),
      (' False ', false),
      ('yes', null),
      (1, null),
      (0, null),
      ([true], null),
      (null, null),
    ]) {
      expect(boolOf(value), expected, reason: '$value');
    }
  });

  /// [valid]: mọi trường khác mặc định. [wrong]: giá trị sai của một trường, và
  /// giá trị đọc được.
  for (final (name, read, valid, wrong) in <(
    String,
    Map<String, dynamic> Function(Map<String, dynamic>),
    Map<String, dynamic>,
    List<(String, Object?, Object?)>
  )>[
    (
      'ProjectInfo',
      (json) => ProjectInfo.fromJson(json).toJson(),
      {
        'name': 'demo',
        'path': '/p/demo',
        'description': 'd',
        'httpPort': 9001,
        'longpollingPort': 9002,
        'createdAt': '2026-01-01',
        'favourite': true,
        'nginxSubdomain': 'sub',
        'dbName': 'db',
      },
      [
        ('name', 1, '1'),
        ('path', 1, '1'),
        ('description', 1, '1'),
        ('httpPort', '9003', 9003),
        ('httpPort', 'x', 8069),
        ('httpPort', null, 8069),
        ('longpollingPort', '9003', 9003),
        ('longpollingPort', <Object>[], 8072),
        ('createdAt', 1, '1'),
        ('favourite', 'false', false),
        ('favourite', 1, false),
        ('nginxSubdomain', 1, '1'),
        ('nginxSubdomain', null, null),
        ('dbName', 1, '1'),
        ('dbName', null, null),
      ],
    ),
    (
      'WorkspaceInfo',
      (json) => WorkspaceInfo.fromJson(json).toJson(),
      {
        'name': 'demo',
        'path': '/p/demo',
        'type': 'Go',
        'description': 'd',
        'createdAt': '2026-01-01',
        'favourite': true,
        'port': 3001,
        'nginxSubdomain': 'sub',
      },
      [
        ('type', 1, '1'),
        ('favourite', 'false', false),
        ('favourite', 1, false),
        ('port', '3002', 3002),
        ('port', 'x', null),
        ('nginxSubdomain', 1, '1'),
        ('nginxSubdomain', null, null),
      ],
    ),
    (
      'Profile',
      (json) => Profile.fromJson(json).toJson(),
      {
        'id': '1',
        'name': 'demo',
        'category': 'general',
        'venvPath': '/v',
        'odooBinPath': '/o',
        'odooSourcePath': '/s',
        'odooVersion': 18,
        'createAddons': false,
        'createThirdPartyAddons': false,
        'createConfigDir': false,
        'dbHost': 'db.test',
        'dbPort': 5433,
        'dbUser': 'me',
        'dbPassword': 'pw',
        'dbSslmode': 'require',
      },
      [
        ('id', 7, '7'),
        ('name', 1, '1'),
        ('category', 1, 'odoo'),
        ('category', 'unknown', 'odoo'),
        ('venvPath', 1, '1'),
        ('odooBinPath', 1, '1'),
        ('odooSourcePath', 1, '1'),
        ('odooVersion', '19', 19),
        ('odooVersion', 'x', 17),
        ('createAddons', 'x', true),
        ('createThirdPartyAddons', 'x', true),
        ('createConfigDir', 'x', true),
        ('dbHost', 1, '1'),
        ('dbHost', null, 'localhost'),
        ('dbPort', '5434', 5434),
        ('dbPort', 'x', 5432),
        ('dbUser', 1, '1'),
        ('dbUser', null, 'odoo'),
        ('dbPassword', 1234, '1234'),
        ('dbSslmode', 1, '1'),
        ('dbSslmode', null, 'prefer'),
      ],
    ),
    (
      'VenvInfo',
      (json) => VenvInfo.fromJson(json).toJson(),
      {
        'path': '/v',
        'pythonVersion': '3.12',
        'pipVersion': '24',
        'label': 'mine',
      },
      [
        ('path', 1, '1'),
        ('pythonVersion', 3.12, '3.12'),
        ('pipVersion', 24, '24'),
        ('label', 2026, '2026'),
        ('label', null, ''),
      ],
    ),
  ]) {
    test('$name reads every field, and a bad one changes only itself', () {
      expect(read(valid), valid);
      for (final (key, value, expected) in wrong) {
        expect(read({...valid, key: value}), {...valid, key: expected},
            reason: '$key: $value');
      }
    });
  }

  // Dialog setup nginx của mọi project đọc danh sách này.
  test('getUsedPorts reads ports of the wrong type', () async {
    final temp = await Directory.systemTemp.createTemp('oac_used_ports_');
    addTearDown(() => temp.delete(recursive: true));
    final io = RedirectConfigIO(temp.path)..checkRedirected();
    for (final name in ['one', 'two', 'web']) {
      await File(p.join(temp.path, '$name.conf')).writeAsString('');
    }
    await File(p.join(temp.path, configFileName)).writeAsString(jsonEncode({
      'settings': {
        'nginx': {'confDir': temp.path},
      },
      'projects': [
        {
          'name': 'one',
          'httpPort': '8069',
          'longpollingPort': 'x',
          'nginxSubdomain': 'one',
        },
        {
          'name': 'two',
          'httpPort': true,
          'longpollingPort': '8172',
          'nginxSubdomain': 'two',
        },
      ],
      'workspaces': [
        {'name': 'web', 'port': '3000', 'nginxSubdomain': 'web'},
      ],
    }));

    expect(await IOOverrides.runWithIOOverrides(NginxService.getUsedPorts, io),
        {8069: 'one', 8172: 'two', 3000: 'web'});
  });

  group('checkPortConflict sees ports written as text:', () {
    for (final (name, http, longpolling, exclude, conflict) in [
      ('HTTP', 8069, 1, null, 'HTTP port 8069 is already used by project "one"'),
      (
        'longpolling',
        1,
        8072,
        null,
        'Longpolling port 8072 is already used by project "one"'
      ),
      (
        'longpolling against HTTP',
        1,
        8069,
        null,
        'Longpolling port 8069 conflicts with HTTP port of project "one"'
      ),
      (
        'HTTP against longpolling',
        8072,
        1,
        null,
        'HTTP port 8072 conflicts with longpolling port of project "one"'
      ),
      ('free ports', 1, 2, null, null),
      // Path trong file là số, còn model đọc nó thành chữ.
      ('the project itself', 8069, 8072, '123', null),
    ]) {
      test(name, () async {
        final temp = await Directory.systemTemp.createTemp('oac_port_conflict_');
        addTearDown(() => temp.delete(recursive: true));
        final io = RedirectConfigIO(temp.path)..checkRedirected();
        await File(p.join(temp.path, configFileName)).writeAsString(jsonEncode({
          'projects': [
            {
              'name': 'one',
              'path': 123,
              'httpPort': '8069',
              'longpollingPort': '8072',
            },
          ],
        }));

        expect(
            await IOOverrides.runWithIOOverrides(
                () => StorageService.checkPortConflict(
                    http, longpolling, exclude),
                io),
            conflict);
      });
    }
  });
}
