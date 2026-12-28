// Regression test cho bug C2: "Setup PostgreSQL" ghi đè project Postgres đã có (mất
// mật khẩu trong .env), và báo thành công cả khi container không chạy. Compose tìm
// container theo tên thư mục, nên project mới còn có thể thay container của một thư
// mục khác.
//
// File là thật, trong thư mục tạm. Lệnh docker là bản giả: `compose up` thật sẽ tạo
// container. Không có gì ở đây đọc config của app.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/constants/app_constants.dart';
import 'package:odoo_auto_config/l10n/app_localizations.dart';
import 'package:odoo_auto_config/models/command_result.dart';
import 'package:odoo_auto_config/screens/settings/pg_setup_dialog.dart';
import 'package:odoo_auto_config/services/new_folder.dart';
import 'package:odoo_auto_config/services/postgres_service.dart';
import 'package:odoo_auto_config/templates/postgres_templates.dart';
import 'package:path/path.dart' as p;

import 'support/fake_folder_picker.dart';
import 'support/folders.dart';
import 'support/mapped_config_io.dart';
import 'support/widget_io.dart';

void main() {
  final l10n = lookupAppLocalizations(const Locale('en'));
  const started = CommandResult(exitCode: 0, stdout: '', stderr: '');
  const noDaemon =
      CommandResult(exitCode: 1, stdout: '', stderr: 'no docker daemon');

  late String temp;
  late String project;

  /// Thư mục mà `docker compose up -d` được chạy trong đó.
  late List<String?> startedIn;
  late CommandResult result;

  /// Trả lời của `docker ps`.
  late CommandResult containers;

  /// Một dòng của `docker ps --format '{{json .}}'`: mọi label nối thành một chuỗi
  /// (`ContainerContext.Labels` của docker CLI). [folder] null = không do Compose tạo.
  /// Docker CLI trước 28.2 không sắp xếp label: [next] đứng ngay sau tên project.
  String container(String name,
          {String compose = 'postgresql', String? folder, String? next}) =>
      jsonEncode({
        'ID': '4f5e6d7c8b9a',
        'Image': 'postgres:16-alpine',
        'Labels': [
          if (folder != null) ...[
            'com.docker.compose.container-number=1',
            'com.docker.compose.project=$compose',
            ?next,
            'com.docker.compose.project.config_files=$folder/docker-compose.yml',
            'com.docker.compose.project.working_dir=$folder',
            'com.docker.compose.service=postgres_db',
          ],
          'org.opencontainers.image.title=postgres',
        ].join(','),
        'Names': name,
        'State': 'exited',
      });

  void running(List<String> lines) => containers =
      CommandResult(exitCode: 0, stdout: lines.join('\n'), stderr: '');

  setUp(() async {
    final created = await Directory.systemTemp.createTemp('oac_pg_setup_');
    addTearDown(() => created.delete(recursive: true));
    temp = await created.resolveSymbolicLinks();
    project = p.join(temp, 'postgresql');

    startedIn = [];
    result = started;
    running([]);
    final original = PostgresService.runCommand;
    addTearDown(() => PostgresService.runCommand = original);
    PostgresService.runCommand = (_, args, {workingDirectory}) async {
      if (args.first == 'ps') {
        // `-a`: container đã dừng cũng bị thay.
        expect(args, ['ps', '-a', '--format', '{{json .}}']);
        return containers;
      }
      expect(args, ['compose', 'up', '-d']);
      startedIn.add(workingDirectory);
      return result;
    };
  });

  /// Những gì app ghi, với mật khẩu và port này.
  Map<String, String> written(String password, int port) => {
        'docker-compose.yml': PostgresTemplates.dockerCompose(),
        'postgresql.conf': PostgresTemplates.postgresqlConf(),
        '.env': PostgresTemplates.envFile(
            user: 'odoo', password: password, hostPort: port),
      };

  /// Project đã có, với dữ liệu của container.
  Map<String, String> existingProject(String path) => fill(path, {
        'docker-compose.yml': 'services: {} # mine\n',
        '.env': 'POSTGRES_PASSWORD=old\n',
        'data/PG_VERSION': '16\n',
        'data/base/1/1': '\x00\xff',
      });

  group('PostgresService.initProject', () {
    late List<String> output;

    Future<String> init({String? retryDir, String? base}) =>
        PostgresService.initProject(
          baseDir: base ?? temp,
          dbUser: 'odoo',
          dbPassword: 'x', // secret-allow
          hostPort: 5433,
          onOutput: output.add,
          retryDir: retryDir,
        );

    setUp(() => output = []);

    for (final exists in [false, true]) {
      test(
          'a failed write leaves '
          '${exists ? 'the empty folder that was there' : 'no folder'}',
          () async {
        if (exists) Directory(project).createSync();
        final before = snapshot(temp);

        // Ghi `.env` thì lỗi, sau khi docker-compose.yml đã có.
        final io = MappedConfigIO(temp, {
          ...nginxSystemFiles,
          p.join(project, '.env'): 'no-such-dir/.env',
        });
        await IOOverrides.runWithIOOverrides(
            () => expectLater(init(), throwsA(isA<FileSystemException>())), io);

        expect(output, contains('[+] Writing .env'));
        expect(snapshot(temp), before);
        expect(startedIn, isEmpty);
      });
    }

    // Regression test for C19: other users of the machine could read the password.
    test('writes a .env that only its owner can read', () async {
      await init();

      expect(snapshot(project)['.env'], written('x', 5433)['.env']);
      final mode = File(p.join(project, '.env')).statSync().mode;
      expect((mode & 0x1ff).toRadixString(8), '600');
    }, skip: Platform.isWindows); // no POSIX modes there

    test('a failed start without an error text says the exit code', () async {
      result = const CommandResult(exitCode: 17, stdout: '', stderr: '');

      await expectLater(
          init(),
          throwsA(isA<PostgresStartException>()
              .having((e) => e.projectDir, 'projectDir', project)
              .having((e) => e.reason, 'reason', 'exit code 17')));
    });

    test('retrying one folder does not allow rewriting another', () async {
      // Không có `data`: thư mục đó một mình cũng đủ để bị từ chối.
      final before = fill(project, {'.env': 'POSTGRES_PASSWORD=old\n'});

      await expectLater(init(retryDir: p.join(temp, 'other', 'postgresql')),
          throwsA(isA<FolderTakenException>()));

      expect(snapshot(project), before);
      expect(startedIn, isEmpty);
    });

    for (final readable in [true, false]) {
      test(
          'a retry rewrites nothing once the data folder '
          '${readable ? 'is filled' : 'cannot be read'}', () async {
        final before = existingProject(project);
        final data = p.join(project, 'data');
        // Trên Linux thư mục này thuộc về user của container.
        if (!readable) lockFolder(data, mode: '000');

        await expectLater(
            init(retryDir: project),
            throwsA(isA<FolderTakenException>()
                .having((e) => e.path, 'path', project)));

        if (!readable) unlockFolder(data);
        expect(snapshot(project), before);
        expect(startedIn, isEmpty);
      });
    }

    /// Project mà lần chạy trước đã ghi, nhưng container không chạy.
    Map<String, String> failedProject() => fill(project, {'.env': 'old\n'});

    for (final retry in [false, true]) {
      final when = retry ? 'on a retry' : 'for a new project';

      for (final (name, line, folder) in [
        (
          'of the same Compose project in another folder',
          container('postgresql-postgres_db-1', folder: '/other/postgresql'),
          '/other/postgresql',
        ),
        (
          'with the same name in another Compose project',
          container('postgres_db', compose: 'db', folder: '/other/db'),
          '/other/db',
        ),
        ('with the same name, made without Compose', container('postgres_db'), ''),
      ]) {
        test('refuses to replace a container $name, $when', () async {
          if (retry) failedProject();
          final before = snapshot(temp);
          running([container('redis', compose: 'cache', folder: '/c'), line]);

          await expectLater(
              init(retryDir: retry ? project : null),
              throwsA(isA<PostgresContainerExistsException>()
                  .having((e) => e.name, 'name', jsonDecode(line)['Names'])
                  .having((e) => e.folder, 'folder', folder)));

          expect(snapshot(temp), before);
          expect(startedIn, isEmpty);
        });
      }

      for (final (stderr, reason) in [
        ('no docker daemon', 'no docker daemon'),
        ('', 'exit code 1'),
      ]) {
        test('writes nothing when docker fails with "$stderr", $when', () async {
          if (retry) failedProject();
          final before = snapshot(temp);
          containers = CommandResult(exitCode: 1, stdout: '', stderr: stderr);

          await expectLater(
              init(retryDir: retry ? project : null),
              throwsA(isA<DockerUnreachableException>()
                  .having((e) => e.reason, 'reason', reason)));

          expect(snapshot(temp), before);
          expect(startedIn, isEmpty);
        });
      }
    }

    test('containers that would not be replaced do not matter', () async {
      running([
        container('my_postgres_db', compose: 'db', folder: '/other/db'),
        container('postgres_db_2', compose: 'postgresql2', folder: '/other/2'),
        container('postgres-dev'),
      ]);

      expect(await init(), project);

      expect(snapshot(project), written('x', 5433));
      expect(startedIn, [project]);
    });

    test('a container whose own folder was deleted may be replaced', () async {
      running([container('postgres_db', folder: project)]);

      expect(await init(), project);

      expect(startedIn, [project]);
    });

    for (final link in [false, true]) {
      test(
          'a retry may replace its own container'
          '${link ? ', which docker lists under another path' : ''}', () async {
        failedProject();
        final alias = p.join(temp, 'alias');
        Link(alias).createSync(temp);
        running([
          container('postgres_db',
              folder: link ? p.join(alias, 'postgresql') : project),
        ]);

        expect(await init(retryDir: project), project);

        expect(snapshot(project), written('x', 5433));
        expect(startedIn, [project]);
      });
    }

    // Docker không escape giá trị của label: dấu phẩy có thể thuộc tên thư mục.
    test('refuses a container whose folder is this one up to a comma', () async {
      final folder = '$project,old/postgresql';
      running([container('postgres_db', folder: folder)]);

      await expectLater(
          init(),
          throwsA(isA<PostgresContainerExistsException>()
              .having((e) => e.folder, 'folder', folder)));

      expect(snapshot(temp), isEmpty);
      expect(startedIn, isEmpty);
    });

    test('a retry may replace its own container under a folder with a comma',
        () async {
      final base = p.join(temp, 'a,b');
      final own = p.join(base, 'postgresql');
      fill(own, {'.env': 'old\n'});
      running([container('postgres_db', folder: own)]);

      expect(await init(base: base, retryDir: own), own);

      expect(snapshot(own), written('x', 5433));
      expect(startedIn, [own]);
    });

    test('refuses a container of the same Compose project when a label of Docker '
        'Desktop follows the project name', () async {
      running([
        container('postgresql-db-1',
            folder: '/other/postgresql',
            next: 'desktop.docker.io/binds/0/Source=/other/postgresql/data'),
      ]);

      await expectLater(
          init(),
          throwsA(isA<PostgresContainerExistsException>()
              .having((e) => e.folder, 'folder', '/other/postgresql')));

      expect(snapshot(temp), isEmpty);
      expect(startedIn, isEmpty);
    });

    const labels = [
      'com.docker.compose.project.working_dir=/other/postgresql',
      'com.docker.compose.project=postgresql',
    ];
    for (final (place, order) in [
      ('last', labels),
      ('first', [...labels.reversed]),
    ]) {
      test('refuses a container of the same Compose project when the project '
          'label comes $place', () async {
        running([
          jsonEncode({
            'Image': 'postgres:16-alpine',
            'Labels': order.join(','),
            'Names': 'postgresql-db-1',
            'State': 'running',
          }),
        ]);

        await expectLater(
            init(),
            throwsA(isA<PostgresContainerExistsException>()
                .having((e) => e.name, 'name', 'postgresql-db-1')
                .having((e) => e.folder, 'folder', '/other/postgresql')));

        expect(snapshot(temp), isEmpty);
        expect(startedIn, isEmpty);
      });
    }
  });

  group('PgSetupDialog', () {
    late int created;

    Future<void> tap(WidgetTester tester, Finder finder) async {
      await tester.tap(finder);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
    }

    Finder field(String label) => find.widgetWithText(TextField, label);
    final create = find.widgetWithText(FilledButton, l10n.postgresSetupDocker);

    /// Mở một dialog mới và chọn thư mục gốc.
    Future<void> open(WidgetTester tester) async {
      FilePicker.platform = FakeFolderPicker(temp);
      created = 0;
      tester.view.physicalSize = const Size(1400, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        key: UniqueKey(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('en'),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => AppDialog.show(
                  context: context,
                  builder: (_) => PgSetupDialog(onCreated: () => created++)),
              child: const Text('open'),
            ),
          ),
        ),
      ));
      await tap(tester, find.text('open'));
      await tap(tester, find.byIcon(Icons.folder_open));
      await tester.enterText(field(l10n.postgresSetupPassword), 'secret');
      await tester.pump();
    }

    Future<void> log(WidgetTester tester, String text) => pumpUntil(tester,
        'log "$text"', () => find.textContaining(text).evaluate().isNotEmpty);

    void expectNotCreated(WidgetTester tester) {
      expect(created, 0);
      expect(find.text(l10n.postgresSetupSuccess(project)), findsNothing);
      expect(find.textContaining('started successfully'), findsNothing);
      // Thử lại được, đóng được.
      expect(tester.widget<FilledButton>(create).onPressed, isNotNull);
      expect(
          tester
              .widget<IconButton>(find.ancestor(
                  of: find.byIcon(Icons.close),
                  matching: find.byType(IconButton)))
              .onPressed,
          isNotNull);
    }

    testWidgets('refuses an existing project and keeps every byte of it',
        (tester) async {
      final before = existingProject(project);
      await tester.runAsync(() async {
        await open(tester);
        await tap(tester, create);
        await log(tester, '[ERROR] ${l10n.folderTaken(project)}');
      });

      expect(snapshot(temp), {
        'postgresql': '<folder>',
        for (final MapEntry(:key, :value) in before.entries)
          'postgresql/$key': value,
      });
      expect(startedIn, isEmpty);
      expect(find.text(l10n.folderTakenPostgres), findsOneWidget);
      expectNotCreated(tester);
    });

    for (final (name, answer, message) in [
      (
        'a container of another folder',
        CommandResult(
            exitCode: 0,
            stdout: container('postgres_db', folder: '/other/postgresql'),
            stderr: ''),
        l10n.postgresContainerExists('postgres_db', '/other/postgresql'),
      ),
      (
        'a container without a folder',
        CommandResult(
            exitCode: 0, stdout: container('postgres_db'), stderr: ''),
        l10n.postgresContainerExists('postgres_db', '-'),
      ),
      (
        'docker not answering',
        noDaemon,
        l10n.postgresDockerUnreachable('no docker daemon'),
      ),
    ]) {
      testWidgets('explains that nothing was created because of $name',
          (tester) async {
        containers = answer;
        await tester.runAsync(() async {
          await open(tester);
          await tap(tester, create);
          await log(tester, '[ERROR] $message');
        });

        expect(snapshot(temp), isEmpty);
        expectNotCreated(tester);
      });
    }

    testWidgets('gives up when docker never answers, with nothing written',
        (tester) async {
      var asked = false;
      PostgresService.runCommand = (_, args, {workingDirectory}) {
        asked = true;
        expect(args.first, 'ps');
        return Completer<CommandResult>().future;
      };
      // Bấm nút ngoài `runAsync`: giới hạn thời gian chạy theo đồng hồ giả của
      // `pump`, còn I/O thật chỉ xong trong `runAsync`.
      Future<void> letIoRun(String what, bool Function() done) async {
        for (var i = 0; i < 500 && !done(); i++) {
          await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 10)));
          await tester.pump();
        }
        expect(done(), isTrue, reason: what);
      }

      await open(tester);
      await tap(tester, create);
      await letIoRun('docker được hỏi', () => asked);
      expect(find.text(l10n.creating), findsOneWidget);

      await tester.pump(const Duration(minutes: 1));
      await tester.pump();

      expect(
          find.textContaining(
              '[ERROR] ${l10n.postgresDockerUnreachable('timeout')}'),
          findsOneWidget);
      expect(snapshot(temp), isEmpty);
      expectNotCreated(tester);
    });

    testWidgets(
        'a container that does not start is a failure; the same dialog can try '
        'again with another port, a new dialog cannot', (tester) async {
      result = noDaemon;
      late Map<String, String> before;
      await tester.runAsync(() async {
        await open(tester);
        await tap(tester, create);
        await log(tester,
            '[ERROR] ${l10n.postgresStartFailed(project, 'no docker daemon')}');
        expect(find.text(l10n.postgresStartRetry), findsOneWidget);
        expectNotCreated(tester);
        expect(startedIn, [project]);
        expect(snapshot(project), written('secret', 5432));

        // Docker đã kịp tạo container và thư mục dữ liệu, còn trống.
        Directory(p.join(project, 'data')).createSync();
        running([container('postgres_db', folder: project)]);
        result = started;
        await tester.enterText(field(l10n.postgresSetupPort), '5440');
        await tap(tester, create);
        await pumpUntil(tester, 'tạo xong',
            () => find.text(l10n.postgresSetupSuccess(project)).evaluate().isNotEmpty);
        expect(created, 1);
        expect(startedIn, [project, project]);
        before = snapshot(project);
        expect(before, {...written('secret', 5440), 'data': '<folder>'});

        await open(tester);
        await tap(tester, create);
        await log(tester, '[ERROR] ${l10n.folderTaken(project)}');
      });

      expect(snapshot(project), before);
      expect(startedIn, [project, project]);
      expectNotCreated(tester);
    });
  });
}
