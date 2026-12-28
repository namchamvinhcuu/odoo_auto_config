// Unit test cho OdooLaunchConfigService.resolve(projectPath).
//
// Feature: "chạy Odoo server làm background process". resolve() là single
// source of truth dựng lệnh `python odoo-bin -c odoo.conf --dev xml` từ
// .vscode/launch.json (khớp VscodeConfigService.generate), có fallback khi
// launch.json thiếu/hỏng.
//
// Test dùng temp dir thật (Directory.systemTemp.createTemp) — chạm File I/O
// thật, cleanup trong tearDown. Không mock filesystem vì resolve() dựa trực
// tiếp vào File.exists().

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/services/odoo_launch_config_service.dart';
import 'package:odoo_auto_config/services/vscode_config_service.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('odoo_launch_cfg_test_');
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  /// Ghi 1 file (tạo parent dir nếu cần) bên trong [tempDir].
  Future<File> writeFile(String relative, String content) async {
    final f = File(p.join(tempDir.path, relative));
    await f.parent.create(recursive: true);
    await f.writeAsString(content);
    return f;
  }

  group('OdooLaunchConfigService.resolve — launch.json hợp lệ', () {
    test('resolve python + odooBin + args + confPath từ launch.json, isRunnable true',
        () async {
      // Arrange: launch.json giống VscodeConfigService.generate.
      const launchJson = '''
{
  "version": "0.2.0",
  "configurations": [
    {
      "name": "Odoo",
      "type": "python",
      "request": "launch",
      "python": "/opt/venv/bin/python",
      "program": "\${workspaceFolder}/odoo/odoo-bin",
      "args": ["-c", "\${workspaceFolder}/odoo.conf", "--dev", "xml"]
    }
  ]
}
''';
      await writeFile('.vscode/launch.json', launchJson);

      // Act
      final config = await OdooLaunchConfigService.resolve(tempDir.path);

      // Assert
      expect(config.python, '/opt/venv/bin/python');
      expect(config.odooBin, p.join(tempDir.path, 'odoo', 'odoo-bin'));
      expect(config.args,
          ['-c', p.join(tempDir.path, 'odoo.conf'), '--dev', 'xml']);
      expect(config.confPath, p.join(tempDir.path, 'odoo.conf'));
      expect(config.workingDirectory, tempDir.path);
      expect(config.isRunnable, isTrue);
    });
  });

  group('OdooLaunchConfigService.resolve — chọn cấu hình (Fix C15)', () {
    const odoo = {
      'python': r'${workspaceFolder}/venv/bin/python',
      'program': r'${workspaceFolder}/odoo/odoo-bin',
      'args': ['-c', r'${workspaceFolder}/dev.conf'],
    };
    const currentFile = {
      'python': '/old/python',
      'program': r'${file}',
      'args': ['--other'],
    };

    for (final (name, configurations, python, program, args) in [
      (
        'cấu hình Odoo đứng sau cấu hình khác',
        [currentFile, odoo],
        'venv/bin/python',
        'odoo/odoo-bin',
        ['-c', 'dev.conf'],
      ),
      (
        'hai cấu hình Odoo → lấy cái đầu',
        [
          odoo,
          {...odoo, 'python': '/second/python'},
        ],
        'venv/bin/python',
        'odoo/odoo-bin',
        ['-c', 'dev.conf'],
      ),
      (
        'không có cấu hình Odoo → lấy cái đầu',
        [
          currentFile,
          {'program': 'x.py'},
        ],
        '/old/python',
        r'${file}',
        ['--other'],
      ),
    ]) {
      test(name, () async {
        await writeFile('.vscode/launch.json',
            jsonEncode({'configurations': configurations}));

        final config = await OdooLaunchConfigService.resolve(tempDir.path);

        // `join` giữ nguyên path tuyệt đối.
        expect(config.python, p.join(tempDir.path, python));
        expect(config.odooBin,
            program == r'${file}' ? program : p.join(tempDir.path, program));
        expect(config.args, [
          args.first,
          for (final conf in args.skip(1)) p.join(tempDir.path, conf),
        ]);
      });
    }
  });

  // Path tuyệt đối và `${workspaceFolder}` đã có ở các nhóm trên.
  group('OdooLaunchConfigService.resolve — python tương đối', () {
    for (final (python, inProject) in [
      ('venv/bin/python', true),
      (r'venv\Scripts\python.exe', true),
      ('python3', false),
    ]) {
      test('$python → ${inProject ? 'trong project' : 'giữ nguyên'}', () async {
        await writeFile(
            '.vscode/launch.json',
            jsonEncode({
              'configurations': [
                {'python': python},
              ],
            }));

        final config = await OdooLaunchConfigService.resolve(tempDir.path);

        expect(config.python,
            inProject ? p.join(tempDir.path, python) : python);
      });
    }
  });

  group('OdooLaunchConfigService.resolve — fallback không có launch.json', () {
    test('synthesize command từ odoo/odoo-bin + venv/bin/python + odoo.conf',
        () async {
      // Arrange: không có launch.json, chỉ có file thật cho fallback.
      // Trên Linux venvPython('venv') = 'venv/bin/python'.
      await writeFile('odoo/odoo-bin', '#!/usr/bin/env python\n');
      await writeFile('venv/bin/python', '');
      await writeFile('odoo.conf', '[options]\n');

      // Act
      final config = await OdooLaunchConfigService.resolve(tempDir.path);

      // Assert: path fallback đúng.
      expect(config.odooBin, p.join(tempDir.path, 'odoo', 'odoo-bin'));
      expect(config.python, p.join(tempDir.path, 'venv', 'bin', 'python'));
      expect(config.confPath, p.join(tempDir.path, 'odoo.conf'));
      // Args được synthesize khi launch.json không cấp.
      expect(config.args,
          ['-c', p.join(tempDir.path, 'odoo.conf'), '--dev', 'xml']);
      expect(config.isRunnable, isTrue);
    });
  });

  group('OdooLaunchConfigService.resolve — launch.json malformed', () {
    test('JSON hỏng không throw, rơi về fallback', () async {
      // Arrange: launch.json cú pháp hỏng + có file fallback thật.
      await writeFile('.vscode/launch.json', '{ this is : not valid json ]');
      await writeFile('odoo/odoo-bin', '#!/usr/bin/env python\n');
      await writeFile('venv/bin/python', '');
      await writeFile('odoo.conf', '[options]\n');

      // Act
      final logs = <String>[];
      final originalDebugPrint = debugPrint;
      debugPrint = (message, {wrapWidth}) => logs.add(message ?? '');
      addTearDown(() => debugPrint = originalDebugPrint);
      final config = await OdooLaunchConfigService.resolve(tempDir.path);

      // Assert: không throw, có log, dùng fallback.
      expect(
          logs.single,
          allOf(contains(p.join(tempDir.path, '.vscode', 'launch.json')),
              contains('FormatException')));
      expect(config.python, p.join(tempDir.path, 'venv', 'bin', 'python'));
      expect(config.odooBin, p.join(tempDir.path, 'odoo', 'odoo-bin'));
      expect(config.confPath, p.join(tempDir.path, 'odoo.conf'));
      expect(config.args,
          ['-c', p.join(tempDir.path, 'odoo.conf'), '--dev', 'xml']);
      expect(config.isRunnable, isTrue);
    });
  });

  group('OdooLaunchConfigService.resolve — launch.json có comment', () {
    // Bug cũ: file mẫu của VSCode mở đầu bằng dòng `//`, jsonDecode ném lỗi và
    // launch.json bị bỏ qua.
    const lines = [
      '// Use IntelliSense to learn about possible attributes.',
      '{',
      '\t// "version": "0.1.0",',
      '  "configurations": [',
      '    {',
      '      //"python": "/old/python",',
      '      "python": "//server/venv/python",',
      '',
      '      // https://code.visualstudio.com',
      '      "args": [',
      '        "-c", "dev.conf",',
      '        // "--http-port", "1111",',
      '        "--proxy=http://localhost:8099/a//b"',
      '      ]',
      '    }',
      '  ]',
      '}',
      '// hết',
    ];
    for (final (name, eol) in [('LF', '\n'), ('CRLF', '\r\n')]) {
      test('$name: bỏ dòng //, giữ // nằm trong chuỗi', () async {
        await writeFile('.vscode/launch.json', lines.join(eol));
        await writeFile('odoo.conf', 'http_port = 8069\n');

        final config = await OdooLaunchConfigService.resolve(tempDir.path);

        expect(config.python, '//server/venv/python');
        expect(config.args,
            ['-c', 'dev.conf', '--proxy=http://localhost:8099/a//b']);
        // `-c` tương đối là so với project, thư mục làm việc của server.
        expect(config.confPath, p.join(tempDir.path, 'dev.conf'));
      });
    }
  });

  group('OdooLaunchConfigService.decodeLaunchJson', () {
    const lines = [
      '/* đầu file: { "url": 1, } */',
      '{ // mở ngoặc, "chưa đóng',
      r'  "url": "http://localhost:8069//a", /* , } "x" */ // cuối dòng',
      r'  "glob": "/* giữ */ **/*.py",',
      r'  "text": "a,} b , ] \" // \\", // sau \" và \\',
      r'  "list": [1, "x,]", 2, /* c */ ],',
      '  "obj": {"a": 1 ,',
      '    // comment giữa dấu phẩy và ngoặc',
      '  },',
      '  /* nhiều',
      '     dòng */',
      '}',
      '// hết',
    ];
    for (final (name, eol) in [('LF', '\n'), ('CRLF', '\r\n')]) {
      test('$name: bỏ comment và dấu phẩy cuối, giữ nguyên chuỗi', () {
        expect(OdooLaunchConfigService.decodeLaunchJson(lines.join(eol)), {
          'url': 'http://localhost:8069//a',
          'glob': '/* giữ */ **/*.py',
          'text': r'a,} b , ] " // \',
          'list': [1, 'x,]', 2],
          'obj': {'a': 1},
        });
      });
    }

    for (final malformed in [
      '',
      '{"a": 1',
      '{"a" 1}',
      '{"a": 1 /* chưa đóng }',
      '{"a": "chưa đóng }',
      '{"a": 1,, }',
    ]) {
      test('vẫn hỏng → FormatException: $malformed', () {
        expect(() => OdooLaunchConfigService.decodeLaunchJson(malformed),
            throwsFormatException);
      });
    }
  });

  // Regression test cho bug: launch.json có comment bị coi là hỏng và bị ghi đè,
  // mất hết cấu hình của người dùng.
  test('VscodeConfigService.generate giữ cấu hình khác khi launch.json có comment',
      () async {
    final launch = await writeFile('.vscode/launch.json', '''
{
  // của tôi
  "configurations": [
    {"name": "Attach", "url": "http://localhost//x", }, /* giữ */
    {"name": "Odoo", "python": "/old"},
  ],
}
''');

    await VscodeConfigService().generate(
      projectPath: tempDir.path,
      configName: 'Odoo',
      venvPath: '/venv',
      odooBinPath: '/odoo/odoo-bin',
    );

    final configs = (jsonDecode(await launch.readAsString())
        as Map<String, dynamic>)['configurations'] as List;
    expect(configs, hasLength(2));
    expect(configs.first, {'name': 'Attach', 'url': 'http://localhost//x'});
    expect(configs.last, containsPair('program', '/odoo/odoo-bin'));
  });

  // Regression test cho bug: ghi lại launch.json làm mất `inputs`, `compounds`.
  test('VscodeConfigService.generate giữ các khóa khác ở cấp ngoài cùng',
      () async {
    const inputs = [
      {'id': 'db', 'type': 'promptString'},
    ];
    const compounds = [
      {
        'name': 'All',
        'configurations': ['Odoo', 'Attach'],
      },
    ];
    final launch = await writeFile('.vscode/launch.json',
        jsonEncode({'inputs': inputs, 'compounds': compounds}));

    await VscodeConfigService().generate(
      projectPath: tempDir.path,
      configName: 'Odoo',
      venvPath: '/venv',
      odooBinPath: '/odoo/odoo-bin',
    );

    expect(jsonDecode(await launch.readAsString()), {
      'version': '0.2.0',
      'configurations': [
        allOf(containsPair('name', 'Odoo'),
            containsPair('program', '/odoo/odoo-bin')),
      ],
      'inputs': inputs,
      'compounds': compounds,
    });
  });

  group('OdooLaunchConfigService.resolve — không đủ điều kiện chạy', () {
    test('thiếu cả python lẫn odoo-bin → isRunnable false', () async {
      // Arrange: temp dir rỗng (không launch.json, không odoo-bin, không venv).

      // Act
      final config = await OdooLaunchConfigService.resolve(tempDir.path);

      // Assert
      expect(config.python, isNull);
      expect(config.odooBin, isNull);
      expect(config.isRunnable, isFalse);
      expect(config.workingDirectory, tempDir.path);
    });
  });

  group('OdooLaunchConfigService.resolve — httpPort detection', () {
    // Feature: detect server-ready qua port thay vì log line (fix bug
    // log_level=error làm mất dòng "HTTP running"). Arg --http-port thắng conf.

    test('đọc http_port từ odoo.conf khi args không có --http-port', () async {
      // Arrange: launch.json trỏ -c ${workspaceFolder}/odoo.conf, conf có port.
      const launchJson = '''
{
  "version": "0.2.0",
  "configurations": [
    {
      "name": "Odoo",
      "type": "python",
      "python": "/opt/venv/bin/python",
      "program": "\${workspaceFolder}/odoo/odoo-bin",
      "args": ["-c", "\${workspaceFolder}/odoo.conf", "--dev", "xml"]
    }
  ]
}
''';
      await writeFile('.vscode/launch.json', launchJson);
      await writeFile('odoo.conf', '[options]\nhttp_port = 8093\n');

      // Act
      final config = await OdooLaunchConfigService.resolve(tempDir.path);

      // Assert
      expect(config.httpPort, 8093);
    });

    for (final (name, line) in [
      ('=', 'http_port = 8094'),
      (':', 'http_port: 8094'),
    ]) {
      test('đọc http_port viết bằng "$name" từ conf của -c tương đối',
          () async {
        await writeFile('.vscode/launch.json',
            '{"configurations": [{"args": ["-c", "conf/dev.conf"]}]}');
        await writeFile('conf/dev.conf', '[options]\n$line\n');
        await writeFile('odoo.conf', 'http_port = 8069\n');

        final config = await OdooLaunchConfigService.resolve(tempDir.path);

        expect(config.confPath, p.join(tempDir.path, 'conf/dev.conf'));
        expect(config.httpPort, 8094);
      });
    }

    test('lấy http_port từ arg --http-port trong launch.json', () async {
      // Arrange: args có --http-port nhưng KHÔNG có -c → không đọc conf.
      const launchJson = '''
{
  "version": "0.2.0",
  "configurations": [
    {
      "name": "Odoo",
      "type": "python",
      "python": "/opt/venv/bin/python",
      "program": "\${workspaceFolder}/odoo/odoo-bin",
      "args": ["--http-port", "8099", "--dev", "xml"]
    }
  ]
}
''';
      await writeFile('.vscode/launch.json', launchJson);

      // Act
      final config = await OdooLaunchConfigService.resolve(tempDir.path);

      // Assert
      expect(config.httpPort, 8099);
    });

    // Conf đọc được mà không nêu cổng thì Odoo dùng 8069, `xmlrpc_port` là tên cũ và
    // tên khóa không phân biệt hoa thường.
    for (final (name, lines, port) in [
      ('không có http_port', 'db_host = localhost', 8069),
      ('http_port bị comment', '; http_port = 9000\n# http_port = 9001', 8069),
      ('xmlrpc_port', 'xmlrpc_port = 8070', 8070),
      ('HTTP_PORT', 'HTTP_PORT = 8071', 8071),
      ('http_port bỏ trống, dòng sau bắt đầu bằng số', 'http_port =\n9002 = x', 8069),
      // Hai tên là một tùy chọn: Odoo lấy dòng cuối.
      ('xmlrpc_port rồi http_port', 'xmlrpc_port = 8069\nhttp_port = 8070', 8070),
      ('http_port rồi xmlrpc_port', 'http_port = 8070\nxmlrpc_port = 8071', 8071),
    ]) {
      test('conf có $name → $port', () async {
        await writeFile('odoo.conf', '[options]\n$lines\n');

        final config = await OdooLaunchConfigService.resolve(tempDir.path);

        expect(config.httpPort, port);
      });
    }

    // Khi đó `~/.odoorc` có thể nêu cổng khác, nên không đoán 8069.
    test('không có conf → httpPort null', () async {
      final config = await OdooLaunchConfigService.resolve(tempDir.path);

      expect(config.confPath, isNull);
      expect(config.httpPort, isNull);
    });

    test('conf không đọc được → httpPort null, không throw', () async {
      final conf = await writeFile('odoo.conf', '');
      // Không phải UTF-8: đọc lỗi trên mọi hệ điều hành, không cần chmod.
      await conf.writeAsBytes([0xff, 0xfe, 0xe9]);

      final config = await OdooLaunchConfigService.resolve(tempDir.path);

      expect(config.confPath, conf.path);
      expect(config.httpPort, isNull);
    });

    test('conf mà -c nêu không tồn tại → httpPort null, không throw', () async {
      await writeFile('.vscode/launch.json',
          '{"configurations": [{"args": ["-c", "missing.conf"]}]}');

      final config = await OdooLaunchConfigService.resolve(tempDir.path);

      expect(config.confPath, p.join(tempDir.path, 'missing.conf'));
      expect(config.httpPort, isNull);
    });

    test('arg --http-port thắng cổng mặc định của conf không nêu cổng',
        () async {
      await writeFile('.vscode/launch.json',
          '{"configurations": [{"args": ["-c", "odoo.conf", "--http-port=8099"]}]}');
      await writeFile('odoo.conf', '[options]\ndb_host = localhost\n');

      final config = await OdooLaunchConfigService.resolve(tempDir.path);

      expect(config.httpPort, 8099);
    });

    test('arg --http-port thắng http_port trong conf', () async {
      // Arrange: cả -c (conf có 8093) lẫn --http-port (8099) trong args.
      const launchJson = '''
{
  "version": "0.2.0",
  "configurations": [
    {
      "name": "Odoo",
      "type": "python",
      "python": "/opt/venv/bin/python",
      "program": "\${workspaceFolder}/odoo/odoo-bin",
      "args": ["-c", "\${workspaceFolder}/odoo.conf", "--http-port", "8099"]
    }
  ]
}
''';
      await writeFile('.vscode/launch.json', launchJson);
      await writeFile('odoo.conf', '[options]\nhttp_port = 8093\n');

      // Act
      final config = await OdooLaunchConfigService.resolve(tempDir.path);

      // Assert: arg override conf.
      expect(config.httpPort, 8099);
    });
  });
}
