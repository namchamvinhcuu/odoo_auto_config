// Regression test cho "Create Database" và "Import Database" của một project:
// - C1: tên đã có dữ liệu bị khởi tạo lại, mật khẩu admin về "admin".
// - C8: dùng nhầm server Postgres, hoặc nhầm odoo.conf.
// - C16: báo "Updated odoo.conf" khi không sửa được gì.
// - C18: `db_user =` trống làm mật khẩu ở dòng sau thành tên user, rồi lộ ra argv.
// - Tên có dấu phẩy làm odoo-bin khởi tạo lại database khác.
// - Lỗi khởi động odoo-bin làm lộ dòng lệnh có mật khẩu.
//
// Docker là bản giả, đi qua `PostgresService.runCommand`. Python là script `sh`
// trong thư mục tạm, ghi lại argv của nó: file `argv` có mặt nghĩa là odoo-bin đã
// được chạy. Không có gì ở đây đọc config của app.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/l10n/app_localizations.dart';
import 'package:odoo_auto_config/models/command_result.dart';
import 'package:odoo_auto_config/models/project_info.dart';
import 'package:odoo_auto_config/screens/odoo_projects/create_db_dialog.dart';
import 'package:odoo_auto_config/screens/odoo_projects/project_database.dart';
import 'package:odoo_auto_config/screens/odoo_projects/project_info_dialog.dart';
import 'package:odoo_auto_config/services/odoo_database_check.dart';
import 'package:odoo_auto_config/services/postgres_service.dart';
import 'package:odoo_auto_config/widgets/log_output.dart';
import 'package:path/path.dart' as p;

import 'support/folders.dart';
import 'support/widget_io.dart';

CommandResult _ok(String stdout) =>
    CommandResult(exitCode: 0, stdout: stdout, stderr: '');

CommandResult _error(String stderr, [int exitCode = 1]) =>
    CommandResult(exitCode: exitCode, stdout: '', stderr: stderr);

void main() {
  final l10n = lookupAppLocalizations(const Locale('en'));

  const conf = 'db_host = localhost\ndb_port = 5433\ndb_user = boss\n'
      'dbfilter = ^.*\$\ndb_name = False\n';
  const linkedConf = 'db_host = localhost\ndb_port = 5433\ndb_user = boss\n'
      'dbfilter = ^erp.*\$\ndb_name = erp\n';
  final exists = _error(
      'createdb: error: database creation failed: ERROR:  database "erp" already exists');

  late String temp;
  late String project;
  late String python;

  /// argv của mọi `docker exec`, trừ các lần đọc danh sách database: project đọc
  /// nó lúc mở, có thể xong sau khi đã bấm tạo.
  late List<List<String>> execs;
  late List<List<String>> listings;
  late List<String> containers;
  late CommandResult createdb;
  late CommandResult probe;
  late CommandResult databases;

  /// Chạy khi app gọi createdb.
  late void Function() onCreatedb;

  /// Tên mà dialog báo cho project.
  late List<String> linked;

  /// Port trên máy của từng container, cho `docker inspect`: `docker ps` không cho
  /// biết port của container đã dừng.
  final hostPorts = <String, int>{};

  /// Một dòng của `docker ps`.
  String container(String name, int port, {String state = 'running'}) {
    hostPorts[name] = port;
    return jsonEncode({
      'Names': name,
      'Image': 'postgres:16',
      'State': state,
      'Ports': state == 'running' ? '0.0.0.0:$port->5432/tcp' : '',
    });
  }

  /// [check] trả lời lần kiểm tra database (`python -c ...`), [exitCode] là của
  /// odoo-bin.
  void writePython({String check = 'echo tables=0', int exitCode = 0}) =>
      writeScript(python, '''
if [ "\$1" = -c ]; then
  echo check >> "$temp/order"
  printf '%s\\n' "\$@" > "$temp/check"
  printf '%s' "\${OAC_DB_PASSWORD-not set}" > "$temp/check-password"
  $check
  exit
fi
echo odoo-bin >> "$temp/order"
printf '%s\\n' "\$@" > "$temp/argv"
exit $exitCode''');

  void writeLaunch(List<String> args) => fill(project, {
        '.vscode/launch.json': jsonEncode({
          'configurations': [
            {
              'python': python,
              'program': r'${workspaceFolder}/odoo/odoo-bin',
              'args': args,
            },
          ],
        }),
      });

  /// argv mà odoo-bin nhận, null khi nó chưa từng chạy.
  List<String>? odooArgs() =>
      snapshot(temp)['argv']?.trimRight().split('\n');

  /// Các tham số của lần kiểm tra, sau `-c` và nội dung script: conf, host, port,
  /// user, tên database, câu SQL.
  List<String> checkArgs() {
    final lines = snapshot(temp)['check']!.trimRight().split('\n');
    return lines.sublist(lines.length - 6);
  }

  setUp(() async {
    final created = await Directory.systemTemp.createTemp('oac_project_db_');
    addTearDown(() => created.delete(recursive: true));
    temp = await created.resolveSymbolicLinks();
    project = p.join(temp, 'demo');
    python = p.join(temp, 'python');
    fill(project, {'odoo.conf': conf});
    writePython();
    writeLaunch(['-c', r'${workspaceFolder}/odoo.conf', '--dev', 'xml']);

    execs = [];
    listings = [];
    linked = [];
    containers = [container('pg_other', 5432), container('pg_mine', 5433)];
    createdb = _ok('');
    probe = _ok('0');
    databases = _ok('erp\nshop');
    onCreatedb = () {};
    // Không trả lại bản thật: danh sách database đọc sau khi tạo có thể còn dở lúc
    // test kết thúc, và sẽ gọi docker, brew thật.
    addTearDown(() => PostgresService.runCommand =
        (_, _, {workingDirectory}) async => _error('the test is over'));
    PostgresService.runCommand = (exe, args, {workingDirectory}) async {
      // Danh sách database của test trước có thể còn dở và gọi vào đây.
      if (Zone.current[#test] != temp) return _error('an earlier test');
      // `brew`, `pg_isready`: máy không có Postgres nào ngoài docker.
      if (p.basename(exe) != 'docker') return _error('not here');
      if (args.first == 'ps') return _ok(containers.join('\n'));
      if (args.first == 'inspect') {
        return _ok(jsonEncode({
          '5432/tcp': [
            {'HostIp': '', 'HostPort': '${hostPorts[args.last]}'},
          ],
        }));
      }
      expect(args.first, 'exec');
      if (args.last.contains('pg_database')) {
        listings.add(args);
        return databases;
      }
      execs.add(args);
      if (!args.contains('createdb')) return probe;
      onCreatedb();
      return createdb;
    };
  });

  /// `tester.runAsync`, có đánh dấu mọi lệnh gọi từ [body] là của test này.
  Future<void> runReal(WidgetTester tester, Future<void> Function() body) =>
      runZoned(() => tester.runAsync(body), zoneValues: {#test: temp});

  Future<void> openProject(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1600, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('en'),
      home: Scaffold(
        body: ProjectInfoDialog(
          project: ProjectInfo(
            name: 'erp',
            path: project,
            description: '',
            httpPort: 8069,
            longpollingPort: 8072,
            createdAt: '2026-01-01',
          ),
          onDbChanged: linked.add,
          onSaved: (_) async {},
          onNginxSetup: (_) async {},
          onNginxRemove: (_) async {},
        ),
      ),
    ));
  }

  Finder inCreate(Finder finder) =>
      find.descendant(of: find.byType(CreateDbDialog), matching: finder);

  List<String> logLines(WidgetTester tester) => [
        for (final log in tester.widgetList<LogOutput>(find.byType(LogOutput)))
          ...log.lines,
      ];

  /// Mở "Create Database", đổi tên nếu có [name], bấm tạo rồi chờ tới lúc dialog
  /// mở khóa. Trả về log.
  Future<List<String>> create(WidgetTester tester, {String? name}) async {
    late List<String> log;
    await runReal(tester, () async {
      await openProject(tester);
      await tester.tap(find.widgetWithText(FilledButton, l10n.createDatabase));
      await pumpUntil(tester, 'CreateDbDialog',
          () => find.byType(CreateDbDialog).evaluate().isNotEmpty);
      await tester.pump(const Duration(milliseconds: 500));
      if (name != null) {
        await tester.enterText(inCreate(find.byType(TextField)), name);
        await tester.pump();
      }
      final button = inCreate(find.byType(FilledButton));
      await tester.tap(button);
      await pumpUntil(
          tester,
          'dialog mở khóa',
          () =>
              logLines(tester).length > 1 &&
              tester.widget<FilledButton>(button).onPressed != null);
      log = logLines(tester);
    });
    expect(
        tester
            .widget<IconButton>(inCreate(find.ancestor(
                of: find.byIcon(Icons.close),
                matching: find.byType(IconButton))))
            .onPressed,
        isNotNull,
        reason: 'dialog phải đóng được');
    return log;
  }

  /// Đóng "Create Database", bấm "Import Database", chờ [shown].
  Future<void> closeAndImport(WidgetTester tester, Finder shown) async {
    await tester.tap(inCreate(find.byIcon(Icons.close)));
    await pumpUntil(tester, 'đóng dialog',
        () => find.byType(CreateDbDialog).evaluate().isEmpty);
    await tester.tap(find.widgetWithText(FilledButton, l10n.importDatabase));
    await pumpUntil(
        tester, 'sau khi bấm Import', () => shown.evaluate().isNotEmpty);
  }

  /// Không gì trong project đổi và odoo-bin chưa từng chạy, từ lúc [before].
  void expectNothingInitialized(Map<String, String> before) {
    expect(odooArgs(), isNull, reason: 'odoo-bin không được chạy');
    expect(snapshot(project), before);
    expect(linked, isEmpty);
  }

  /// argv của odoo-bin, nối tới đúng [server] mà createdb đã dùng: mặc định là
  /// server của [conf].
  List<String> initArgs(String confPath, String name,
          {List<String> server = const [
            '--db_host=localhost', '--db_port=5433', '--db_user=boss', //
          ]}) =>
      [
        p.join(project, 'odoo', 'odoo-bin'),
        '-c', confPath, ...server, '-d', name, '-i', 'base', //
        '--stop-after-init', '--load-language=en_US', '--without-demo=all',
      ];

  group('create, on a name that exists (Fix C1)', () {
    for (final (name, answer, message) in [
      ('holds tables', _ok('212'), l10n.dbExistsNotEmpty('erp')),
      ('gives no count', _ok(''), l10n.dbExistsNotEmpty('erp')),
      ('gives more than a count', _ok('0\n0'), l10n.dbExistsNotEmpty('erp')),
      ('cannot be asked', _error('connection refused', 2), 'connection refused'),
    ]) {
      testWidgets('never initializes a database that $name', (tester) async {
        createdb = exists;
        probe = answer;
        final before = snapshot(project);

        final log = await create(tester);

        expect(log.last, startsWith('[ERROR] '));
        expect(log.last, contains(message));
        expectNothingInitialized(before);
      });
    }

    testWidgets('initializes one that is still empty', (tester) async {
      createdb = exists;

      final log = await create(tester);

      expect(odooArgs(), initArgs(p.join(project, 'odoo.conf'), 'erp'));
      expect(log, contains('[+] ${l10n.dbCreated('erp')}'));
      expect(linked, ['erp']);
    });

    testWidgets('never initializes a database of the server itself',
        (tester) async {
      final before = snapshot(project);

      final log = await create(tester, name: 'postgres');

      expect(log.last, '[ERROR] ${l10n.dbExistsNotEmpty('postgres')}');
      expect(execs, isEmpty);
      expectNothingInitialized(before);
    });

    // Odoo tách giá trị của `-d` ở dấu phẩy (odoo/cli/server.py) và cài `base` vào
    // từng tên: "new,shop" khởi tạo lại database "shop" đang dùng.
    testWidgets('never passes a list of names to odoo-bin', (tester) async {
      final before = snapshot(project);

      final log = await create(tester, name: 'new,shop');

      expect(log.last, '[ERROR] ${l10n.dbNameInvalid}');
      expect(execs, isEmpty);
      expectNothingInitialized(before);
    });
  });

  // Port của container có thể dẫn tới một Postgres khác: lần kiểm tra cuối đi qua
  // đúng kết nối của Odoo, ngay trước `-i base`.
  group('last check before odoo-bin', () {
    testWidgets('refuses a database that holds tables', (tester) async {
      writePython(check: 'echo tables=5');
      final before = snapshot(project);

      final log = await create(tester);

      expect(log.last, '[ERROR] ${l10n.dbOnOtherServer('erp', 5433)}');
      expectNothingInitialized(before);
    });

    // Database trong container vẫn trống: chọn nó thì không có gì để dùng.
    for (final locale in AppLocalizations.supportedLocales) {
      test('names the port and does not suggest "Select Database": $locale',
          () {
        final l10n = lookupAppLocalizations(locale);

        final message = databaseProblem(
            l10n, const OtherServerDatabaseException('erp', 5433));

        expect(message, allOf(contains('5433'), contains('"erp"')));
        expect(message, isNot(contains(l10n.selectDatabase)));
      });
    }

    testWidgets('reaches odoo-bin with an interpreter relative to the project',
        (tester) async {
      python = p.join(project, 'venv', 'bin', 'python');
      writePython();
      python = 'venv/bin/python';
      writeLaunch(['-c', r'${workspaceFolder}/odoo.conf']);

      await create(tester);

      expect(odooArgs(), initArgs(p.join(project, 'odoo.conf'), 'erp'));
      expect(linked, ['erp']);
    });

    for (final (name, answer, reason) in [
      (
        'fails, with the last line of stderr',
        'echo tables=0; echo Traceback >&2; echo "no module psycopg2" >&2; exit 1',
        'no module psycopg2',
      ),
      ('fails without a word', 'exit 7', 'exit code 7'),
      ('answers something else', 'echo hello', 'exit code 0'),
      ('answers nothing', ':', 'exit code 0'),
    ]) {
      testWidgets('refuses when it $name', (tester) async {
        writePython(check: answer);
        final before = snapshot(project);

        final log = await create(tester);

        expect(log.last, '[ERROR] ${l10n.dbOdooCannotOpen(reason)}');
        expectNothingInitialized(before);
      });
    }

    testWidgets('refuses when Python is missing', (tester) async {
      File(python).deleteSync();
      final before = snapshot(project);

      final log = await create(tester);

      expect(log.last,
          '[ERROR] ${l10n.dbOdooCannotOpen('No such file or directory')}');
      expectNothingInitialized(before);
    });

    testWidgets('gets the password of launch.json in the environment only',
        (tester) async {
      const password = 'hunter2'; // secret-allow
      writeLaunch(['-c', r'${workspaceFolder}/odoo.conf', '-w', password]);
      writePython(check: 'echo "access denied" >&2; exit 1');
      final printed = <String>[];
      final original = debugPrint;
      debugPrint = (message, {wrapWidth}) => printed.add('$message');
      late List<String> log;
      try {
        log = await create(tester);
      } finally {
        debugPrint = original;
      }

      expect(snapshot(temp)['check-password'], password);
      expect(snapshot(temp)['check'], isNot(contains(password)));
      expect(printed.join('\n'), contains('access denied'));
      expect([...log, ...printed].where((line) => line.contains(password)),
          isEmpty);
    });
  });

  testWidgets('create makes the database, checks it, initializes it and links it',
      (tester) async {
    onCreatedb = () => File(p.join(temp, 'order'))
        .writeAsStringSync('createdb\n', mode: FileMode.append);

    final log = await create(tester);

    expect(snapshot(temp)['order'], 'createdb\ncheck\nodoo-bin\n');
    expect(checkArgs(), [
      p.join(project, 'odoo.conf'), 'localhost', '5433', 'boss', 'erp', //
      PostgresService.userTableCount,
    ]);
    expect(snapshot(temp)['check-password'], 'not set');
    expect(execs.first, [
      'exec', 'pg_mine', 'createdb', '-U', 'boss', //
      '--maintenance-db=postgres', '--', 'erp',
    ]);
    expect(odooArgs(), initArgs(p.join(project, 'odoo.conf'), 'erp'));
    expect(snapshot(project)['odoo.conf'], linkedConf);
    expect(log, contains('[+] Updated odoo.conf'));
    expect(linked, ['erp']);
  });

  testWidgets('create reports another createdb error and stops', (tester) async {
    createdb = _error('role "boss" does not exist');
    final before = snapshot(project);

    final log = await create(tester);

    expect(log.last, '[ERROR] pg_mine: role "boss" does not exist');
    expect(execs, hasLength(1));
    expectNothingInitialized(before);
  });

  testWidgets('create links nothing when odoo-bin fails', (tester) async {
    writePython(exitCode: 3);

    final log = await create(tester);

    expect(log.last, '[ERROR] Odoo init failed with exit code 3');
    expect(odooArgs(), isNotNull);
    expect(snapshot(project)['odoo.conf'], conf);
    expect(linked, isEmpty);
  });

  group('server (Fix C8)', () {
    testWidgets('create names the port when no running container is on it',
        (tester) async {
      containers = [
        container('pg_other', 5432),
        container('pg_mine', 5433, state: 'exited'),
      ];
      final before = snapshot(project);

      final log = await create(tester);

      expect(log.last, '[ERROR] ${l10n.noPostgresContainerOnPort(5433)}');
      expect(execs, isEmpty);
      expectNothingInitialized(before);
    });

    testWidgets('create refuses a db_host on another machine', (tester) async {
      fill(project, {'odoo.conf': conf.replaceFirst('localhost', '10.0.0.7')});
      final before = snapshot(project);

      final log = await create(tester);

      expect(log.last, '[ERROR] ${l10n.dbHostRemote('10.0.0.7')}');
      expect(execs, isEmpty);
      expectNothingInitialized(before);
    });

    testWidgets('create uses port 5432 when the conf names none',
        (tester) async {
      fill(project, {'odoo.conf': conf.replaceFirst('db_port = 5433\n', '')});
      containers = [container('pg_other', 5440), container('pg_std', 5432)];

      await create(tester);

      expect(execs.first.take(3), ['exec', 'pg_std', 'createdb']);
    });

    testWidgets('create uses the first running container without a conf',
        (tester) async {
      Directory(project).deleteSync(recursive: true);
      Directory(project).createSync();
      containers = [
        container('pg_stopped', 5432, state: 'exited'),
        container('pg_first', 5440),
        container('pg_second', 5432),
      ];

      final log = await create(tester);

      expect(execs.first, [
        'exec', 'pg_first', 'createdb', '-U', 'odoo', //
        '--maintenance-db=postgres', '--', 'erp',
      ]);
      expect(log, contains('[WARN] odoo.conf not found'));
      expect(odooArgs(), isNull);
      expect(linked, ['erp']);
    });

    testWidgets('database options of launch.json win and reach odoo-bin',
        (tester) async {
      fill(project, {'odoo.conf': conf.replaceFirst('localhost', '10.0.0.7')});
      containers.add(container('pg_launch', 5440));
      writeLaunch([
        '-c', r'${workspaceFolder}/odoo.conf', '--db_host=localhost', //
        '--db_port', '5440', '-r', 'me', '-w', 'pw',
      ]);

      await create(tester);

      expect(execs.first.take(5), ['exec', 'pg_launch', 'createdb', '-U', 'me']);
      expect(
          odooArgs(),
          initArgs(p.join(project, 'odoo.conf'), 'erp', server: [
            '--db_host=localhost', '--db_port=5440', //
            '--db_user=me', '--db_password=pw',
          ]));
      expect(checkArgs().sublist(1, 5), ['localhost', '5440', 'me', 'erp']);
    });

    testWidgets('create and import refuse a conf without db_host',
        (tester) async {
      fill(project,
          {'odoo.conf': conf.replaceFirst('db_host = localhost\n', '')});
      final before = snapshot(project);

      final log = await create(tester);

      expect(log.last, '[ERROR] ${l10n.dbHostNotSet}');
      await runReal(tester, () => closeAndImport(tester, find.byType(SnackBar)));
      expect(find.text(l10n.listDatabasesFailed(l10n.dbHostNotSet)),
          findsOneWidget);
      expect(execs, isEmpty);
      expect(listings, isEmpty);
      expectNothingInitialized(before);
    });
  });

  group('conf (Fix C8)', () {
    testWidgets('create reads and edits the conf named with -c, not odoo.conf',
        (tester) async {
      fill(project, {
        'odoo.conf': conf.replaceFirst('5433', '5432'),
        'config/dev.conf': conf,
      });
      writeLaunch(['-c', r'${workspaceFolder}/config/dev.conf']);
      final before = snapshot(project);

      await create(tester);

      expect(execs.first.take(3), ['exec', 'pg_mine', 'createdb']);
      expect(
          odooArgs(), initArgs(p.join(project, 'config', 'dev.conf'), 'erp'));
      expect(snapshot(project), {...before, 'config/dev.conf': linkedConf});
    });

    testWidgets('create does not edit a conf outside the project, and says so',
        (tester) async {
      final shared = p.join(temp, 'shared.conf');
      fill(temp, {'shared.conf': conf});
      writeLaunch(['-c', shared]);
      final before = snapshot(project);

      final log = await create(tester);

      expect(odooArgs(), initArgs(shared, 'erp'));
      expect(log, contains('[WARN] ${l10n.odooConfDbOutsideProject}'));
      expect(log, isNot(contains('[+] Updated odoo.conf')));
      expect(snapshot(temp)['shared.conf'], conf);
      expect(snapshot(project), before);
    });

    testWidgets('create stops when the conf cannot be read', (tester) async {
      writeLaunch(['-c', 'missing.conf']);
      final before = snapshot(project);

      await runReal(tester, () async {
        await openProject(tester);
        await tester.tap(find.widgetWithText(FilledButton, l10n.createDatabase));
        await pumpUntil(tester, 'thông báo',
            () => find.byType(SnackBar).evaluate().isNotEmpty);
      });

      expect(find.textContaining(p.join(project, 'missing.conf')),
          findsOneWidget);
      expect(find.byType(CreateDbDialog), findsNothing);
      expect(execs, isEmpty);
      expectNothingInitialized(before);
    });
  });

  group('result of the conf edit (Fix C16)', () {
    testWidgets('create says that the conf has no line to edit', (tester) async {
      const bare = 'db_host = localhost\ndb_port = 5433\n';
      fill(project, {'odoo.conf': bare});

      final log = await create(tester);

      expect(log, contains('[WARN] ${l10n.odooConfDbLineMissing}'));
      expect(log, isNot(contains('[+] Updated odoo.conf')));
      expect(snapshot(project)['odoo.conf'], bare);
      expect(linked, ['erp']);
    });

    testWidgets('create says that launch.json wins over the edited conf',
        (tester) async {
      writeLaunch(['-c', r'${workspaceFolder}/odoo.conf', '-d', 'other']);

      final log = await create(tester);

      expect(log, contains('[WARN] ${l10n.odooConfDbFixedByLaunchJson}'));
      expect(log, isNot(contains('[+] Updated odoo.conf')));
      expect(snapshot(project)['odoo.conf'], linkedConf);
    });

    testWidgets('create says that the conf cannot be written', (tester) async {
      final file = p.join(project, 'odoo.conf');
      expect(Process.runSync('chmod', ['444', file]).exitCode, 0);

      final log = await create(tester);

      final warning = log.singleWhere((line) => line.startsWith('[WARN] '));
      expect(warning, contains(file));
      expect(warning, isNot(contains('already exists')));
      expect(log, isNot(contains('[+] Updated odoo.conf')));
      expect(snapshot(project)['odoo.conf'], conf);
    });
  });

  group('import', () {
    /// Bấm "Import Database", chờ [shown].
    Future<void> tapImport(WidgetTester tester, Finder shown) async {
      await tester.tap(find.widgetWithText(FilledButton, l10n.importDatabase));
      await pumpUntil(
          tester, 'sau khi bấm Import', () => shown.evaluate().isNotEmpty);
      await tester.pump(const Duration(milliseconds: 500));
    }

    Future<void> select(WidgetTester tester, String name) async {
      await openProject(tester);
      final option = find.widgetWithText(SimpleDialogOption, name);
      await tapImport(tester, option);
      await tester.tap(option);
      await pumpUntil(tester, 'đã chọn', () => linked.isNotEmpty);
      await tester.pump(const Duration(milliseconds: 500));
    }

    testWidgets('lists the databases of the server of the -c conf and links the '
        'chosen one there', (tester) async {
      fill(project, {
        'odoo.conf': conf.replaceFirst('5433', '5432'),
        'config/dev.conf': conf,
      });
      writeLaunch(['--config=config/dev.conf']);
      final before = snapshot(project);

      await runReal(tester, () => select(tester, 'erp'));

      expect(listings, isNotEmpty);
      for (final args in listings) {
        expect(args.take(6), ['exec', 'pg_mine', 'psql', '-X', '-U', 'boss']);
      }
      expect(snapshot(project), {...before, 'config/dev.conf': linkedConf});
      expect(linked, ['erp']);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('says that the conf has no line to edit', (tester) async {
      fill(
          project, {'odoo.conf': 'db_host = localhost\ndb_port = 5433\n'});

      await runReal(tester, () => select(tester, 'shop'));

      expect(find.text(l10n.odooConfDbLineMissing), findsOneWidget);
      expect(linked, ['shop']);
    });

    for (final (name, setServer, message) in [
      (
        'names the port when no running container is on it',
        () => containers = [container('pg_other', 5432)],
        l10n.listDatabasesFailed(l10n.noPostgresContainerOnPort(5433)),
      ),
      (
        'refuses a db_host on another machine',
        () => fill(
            project, {'odoo.conf': conf.replaceFirst('localhost', '10.0.0.7')}),
        l10n.listDatabasesFailed(l10n.dbHostRemote('10.0.0.7')),
      ),
      (
        'says that the server has no database',
        () => databases = _ok(''),
        l10n.noDatabases,
      ),
    ]) {
      testWidgets(name, (tester) async {
        setServer();
        await runReal(tester, () async {
          await openProject(tester);
          await tapImport(tester, find.byType(SnackBar));
        });
        expect(find.text(message), findsOneWidget);
        expect(linked, isEmpty);
      });
    }
  });

  testWidgets('an empty db_user never takes the password below it (Fix C18)',
      (tester) async {
    const password = 'hunter2'; // secret-allow
    fill(project, {
      'odoo.conf': 'db_host = localhost\ndb_port = 5433\n'
          'db_user =\ndb_password = $password\n',
    });
    // Postgres nhắc lại tên user trong lỗi.
    final original = PostgresService.runCommand;
    final all = <String>[];
    PostgresService.runCommand = (exe, args, {workingDirectory}) async {
      all.addAll(args);
      final result = await original(exe, args);
      final user = args.indexOf('-U');
      return user < 0 ? result : _error('role "${args[user + 1]}" is unknown');
    };

    final log = await create(tester);

    expect(log.last, '[ERROR] pg_mine: role "odoo" is unknown');
    await runReal(tester, () => closeAndImport(tester, find.byType(SnackBar)));
    expect(find.textContaining('role "odoo" is unknown'), findsOneWidget);
    expect(find.textContaining(password), findsNothing);
    expect(all, isNotEmpty);
    expect(all.where((arg) => arg.contains(password)), isEmpty);
  });

  // `ProcessException.toString()` chứa cả dòng lệnh, gồm `--db_password=`.
  testWidgets('a failed start of odoo-bin does not show the password',
      (tester) async {
    const password = 'hunter2'; // secret-allow
    writeLaunch(['-c', r'${workspaceFolder}/odoo.conf', '-w', password]);
    onCreatedb = () => Directory(project).renameSync('$project-moved');
    final printed = <String>[];
    final original = debugPrint;
    debugPrint = (message, {wrapWidth}) => printed.add('$message');
    late List<String> log;
    try {
      log = await create(tester);
    } finally {
      debugPrint = original;
    }

    expect(odooArgs(), isNull);
    expect(log.last, startsWith('[ERROR] '));
    expect(log.last, isNot('[ERROR] '), reason: 'phải nói lý do');
    expect(printed.join('\n'), contains('creating erp failed'));
    expect([...log, ...printed].where((line) => line.contains(password)),
        isEmpty);
    expect(linked, isEmpty);
  });
}
