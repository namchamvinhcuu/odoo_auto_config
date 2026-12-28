// Mọi cách đóng app đều đi qua `AppShutdown`, và chỉ thoát một lần. Regression test
// cho bug C7: Cmd+Q không đi qua `onWindowClose`, nên server Odoo còn sống.
//
// Config nằm trong thư mục tạm, xem `support/home_io.dart`; kênh của cửa sổ là bản
// giả. Binding của test dừng `runApp` trước khi dựng giao diện, nên `main()` thật không
// hỏi docker hay mạng.

import 'dart:async';
import 'dart:io';
import 'dart:ui' show AppExitResponse, PlatformDispatcher;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/main.dart' as app;
import 'package:odoo_auto_config/providers/docker_status_provider.dart';
import 'package:odoo_auto_config/providers/update_provider.dart';
import 'package:odoo_auto_config/services/app_shutdown.dart';
import 'package:odoo_auto_config/services/instance_service.dart';
import 'package:path/path.dart' as p;

import 'support/fake_odoo.dart';
import 'support/home_io.dart';

class _FakeDockerStatusNotifier extends DockerStatusNotifier {
  @override
  DockerStatus build() => const DockerStatus();
}

class _FakeUpdateNotifier extends UpdateNotifier {
  @override
  UpdateState build() => const UpdateState();
}

/// `main()` theo dõi thư mục `instances`, rồi thư mục config ngay trước `runApp`; việc
/// theo dõi thư mục config bị từ chối.
final class _MainIO extends HomeIO {
  _MainIO(super.tempDir);

  final signals = StreamController<FileSystemEvent>();
  var refused = 0;

  @override
  Stream<FileSystemEvent> fsWatch(String path, int events, bool recursive) {
    if (path == instancesDir) return signals.stream;
    refused++;
    throw FileSystemException('Permission denied', path);
  }
}

void main() {
  late Directory temp;
  late int stops;
  late List<int> exits;

  setUp(() async {
    final created = await Directory.systemTemp.createTemp('oac_exit_paths_');
    temp = Directory(await created.resolveSymbolicLinks());
    addTearDown(() => temp.delete(recursive: true));
    IOOverrides.global = HomeIO(temp.path)..checkRedirected();
    addTearDown(() => IOOverrides.global = null);

    stops = 0;
    exits = [];
    final stopServers = AppShutdown.stopServers;
    final exitApp = AppShutdown.exitApp;
    addTearDown(() {
      AppShutdown.stopServers = stopServers;
      AppShutdown.exitApp = exitApp;
      AppShutdown.reset();
    });
    AppShutdown.reset();
    AppShutdown.stopServers = () async => stops++;
    AppShutdown.exitApp = exits.add;
  });

  group('HomeScreen', () {
    Future<void> open(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1600, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          dockerStatusProvider.overrideWith(_FakeDockerStatusNotifier.new),
          updateProvider.overrideWith(_FakeUpdateNotifier.new),
        ],
        child: const app.OdooAutoConfigApp(),
      ));
      await tester.pump();
    }

    /// Lời gọi mà phần native gửi tới app.
    Future<Object?> fromNative(WidgetTester tester, String channel,
        MethodCodec codec, MethodCall call) async {
      final reply = Completer<ByteData?>();
      await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
          channel, codec.encodeMethodCall(call), reply.complete);
      final data = await reply.future;
      return data == null ? null : codec.decodeEnvelope(data);
    }

    Future<Object?> closeWindow(WidgetTester tester) => fromNative(
        tester,
        'window_manager',
        const StandardMethodCodec(),
        const MethodCall('onEvent', {'eventName': 'close'}));

    Future<Object?> pressCmdQ(WidgetTester tester) => fromNative(
        tester,
        SystemChannels.platform.name,
        SystemChannels.platform.codec,
        const MethodCall('System.requestAppExit', <Object?>[]));

    /// Dọn file của cửa sổ là I/O thật, nên xen kẽ I/O với các lần vẽ.
    Future<void> settle(WidgetTester tester, bool Function() done) async {
      for (var i = 0; i < 500 && !done(); i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 5)));
        await tester.pump();
      }
    }

    testWidgets('closing the window shuts the app down', (tester) async {
      await open(tester);

      unawaited(closeWindow(tester));
      await settle(tester, () => exits.isNotEmpty);

      expect(stops, 1);
      expect(exits, [0]);
    });

    // Câu trả lời `exit` chỉ đến sau khi tắt xong; trong lúc đó Cmd+Q lần thứ hai
    // đóng app ngay, server còn sống. Vì vậy trả lời `cancel` ngay, rồi tự thoát.
    testWidgets('an exit request is answered with cancel while the servers stop',
        (tester) async {
      final stopping = Completer<void>();
      AppShutdown.stopServers = () {
        stops++;
        return stopping.future;
      };
      await open(tester);

      AppExitResponse? answer;
      unawaited(tester.binding
          .handleRequestAppExit()
          .then((response) => answer = response));
      await tester.pump();
      final whileStopping = (answer: answer, stops: stops, exits: [...exits]);
      stopping.complete();
      await settle(tester, () => exits.isNotEmpty);

      expect(exits, [0]);
      expect(whileStopping.stops, 1);
      expect(whileStopping.exits, isEmpty);
      expect(whileStopping.answer, AppExitResponse.cancel);
    });

    testWidgets('two exit requests and a window close exit once',
        (tester) async {
      final stopping = Completer<void>();
      AppShutdown.stopServers = () {
        stops++;
        return stopping.future;
      };
      await open(tester);

      final answers = <Object?>[];
      unawaited(pressCmdQ(tester).then(answers.add));
      unawaited(pressCmdQ(tester).then(answers.add));
      unawaited(closeWindow(tester));
      await tester.pump();
      final early = [...answers];
      stopping.complete();
      await settle(tester, () => exits.isNotEmpty);
      // Một lần thoát thứ hai sẽ đến ngay sau đó.
      for (var i = 0; i < 5; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 5)));
        await tester.pump();
      }

      expect(stops, 1);
      expect(exits, [0]);
      expect(early, [
        {'response': 'cancel'},
        {'response': 'cancel'},
      ]);
    });
  });

  test('main() makes the shutdown stop the servers, also on quit-all', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const display = {
      'id': '1',
      'size': {'width': 1600.0, 'height': 1000.0},
      'visiblePosition': {'dx': 0.0, 'dy': 0.0},
    };
    for (final (channel, answers) in <(String, Map<String, Object>)>[
      (
        'window_manager',
        {
          'isMinimized': false,
          'getBounds': {'x': 0.0, 'y': 0.0, 'width': 800.0, 'height': 600.0},
        }
      ),
      (
        'dev.leanflutter.plugins/screen_retriever',
        {
          'getPrimaryDisplay': display,
          'getAllDisplays': {
            'displays': [display],
          },
          'getCursorScreenPoint': {'dx': 0.0, 'dy': 0.0},
        }
      ),
    ]) {
      messenger.setMockMethodCallHandler(
          MethodChannel(channel), (call) async => answers[call.method]);
      addTearDown(() =>
          messenger.setMockMethodCallHandler(MethodChannel(channel), null));
    }
    final onError = FlutterError.onError;
    final onPlatformError = PlatformDispatcher.instance.onError;
    addTearDown(() {
      FlutterError.onError = onError;
      PlatformDispatcher.instance.onError = onPlatformError;
    });
    final io = _MainIO(temp.path);
    IOOverrides.global = io;
    addTearDown(InstanceService.stopWatching);

    // A13: một bước khởi động bị lỗi không được giữ cửa sổ trắng.
    StackTrace? stopped;
    runZonedGuarded(app.main, (_, stack) => stopped = stack);
    await waitFor('main() chạy tới runApp', () => stopped != null);
    expect('$stopped', contains('runApp'));
    expect(io.refused, 1);

    // Nơi duy nhất nối các server với `AppShutdown`.
    expect('${AppShutdown.stopServers}', contains("'stopAll'"));
    final registered = File(p.join(io.instancesDir, '$pid.json'));
    expect(registered.existsSync(), isTrue);

    io.signals.add(
        FileSystemCreateEvent(p.join(io.instancesDir, '.quit_all'), false));
    await waitFor('app thoát', () => exits.isNotEmpty);
    expect(exits, [0]);
    expect(registered.existsSync(), isFalse);
  });

  // Các đường cập nhật và menu khay không chạy được trong test: chúng cài bản mới
  // hoặc cần khay thật.
  test('only AppShutdown calls exit', () {
    IOOverrides.global = null;
    final callers = [
      for (final file in Directory('lib').listSync(recursive: true))
        if (file is File &&
            file.path.endsWith('.dart') &&
            RegExp(r'(?<![\w.])exit\(|[=:]\s*exit[;,]')
                .hasMatch(file.readAsStringSync()))
          p.basename(file.path),
    ];

    expect(callers, ['app_shutdown.dart']);
  });
}
