// Regression test cho bug: `setupOdoo`/`setupGeneric`/`removeNginx` bỏ qua kết
// quả của bước sửa hosts và reload nginx, nên lỗi ở đó không ai biết. Nay trả
// về `warning`, không ném lỗi vì conf đã được ghi/xóa rồi.
//
// Bước hosts còn phải: không ném khi hosts không đọc được, so khớp nguyên tên
// host (không phải chuỗi con), đọc lại hosts sau lệnh sửa, và không đụng tới
// dòng của domain khác.
//
// ── An toàn ──
// `NginxService.runCommand` luôn là bản giả (bản thật hỏi mật khẩu admin, sửa
// /etc/hosts và reload container nginx thật). `IOOverrides` chuyển config, hosts
// và conf vào thư mục tạm; mọi `File` khác ném lỗi. Nhóm "lệnh hosts thật" chạy
// lệnh do app sinh ra sau khi đã đổi path sang file tạm và bỏ quyền admin; nếu
// không đổi được thì dừng, không chạy.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/models/command_result.dart';
import 'package:odoo_auto_config/services/nginx_service.dart';
import 'package:odoo_auto_config/templates/nginx_templates.dart';
import 'package:path/path.dart' as p;

const _ok = CommandResult(exitCode: 0, stdout: '', stderr: '');
const _reloadFailed = CommandResult(
    exitCode: 1, stdout: '', stderr: 'container nginx-test is not running');
const _hostsFailed =
    CommandResult(exitCode: 1, stdout: '', stderr: 'User canceled. (-128)');

void main() {
  const domain = 'demo.x.test';
  const domainLine = '127.0.0.1\t$domain\n';
  const otherLine = '127.0.0.1\tlocalhost\n';
  late Directory tmp;
  late File conf;
  late File hosts;
  late Future<CommandResult> Function(List<String> args) runHosts;
  late CommandResult reloadResult;
  late List<({String kind, String command, bool confExists})> calls;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('nginx_not_applied_test_');
    conf = File(p.join(tmp.path, 'demo.conf'));
    hosts = File(p.join(tmp.path, 'fake_hosts'));
    await hosts.writeAsString(otherLine);
    await File(p.join(tmp.path, 'fake_config.json')).writeAsString(jsonEncode({
      'settings': {
        'nginx': {
          'confDir': tmp.path,
          'domainSuffix': '.x.test',
          'containerName': 'nginx-test',
        },
      },
    }));
    // Lệnh sửa hosts thành công: thêm dòng nếu chưa có, xóa dòng nếu đã có.
    runHosts = (_) async {
      final old = await hosts.readAsString(encoding: latin1);
      final kept = old.replaceAll(
          RegExp('^${RegExp.escape(domainLine)}', multiLine: true), '');
      await hosts.writeAsString(kept == old ? '$old$domainLine' : kept,
          encoding: latin1);
      return _ok;
    };
    reloadResult = _ok;
    calls = [];

    final original = NginxService.runCommand;
    addTearDown(() => NginxService.runCommand = original);
    NginxService.runCommand = (executable, args) async {
      final isReload = args.contains('reload');
      calls.add((
        kind: isReload ? 'reload' : 'hosts',
        command: args.join(' '),
        confExists: conf.existsSync(),
      ));
      return isReload ? reloadResult : await runHosts(args);
    };
  });

  tearDown(() => tmp.delete(recursive: true));

  Future<T> isolated<T>(Future<T> Function() call) => IOOverrides.runZoned(
        call,
        createFile: (path) {
          final name = p.basename(path);
          final target = switch (name) {
            'odoo_auto_config.json' => p.join(tmp.path, 'fake_config.json'),
            'hosts' => hosts.path,
            'docker' => p.join(tmp.path, 'khong_co_docker'),
            _ when name.startsWith('odoo_hosts_') => p.join(tmp.path, name),
            _ when path == conf.path => path,
            _ => throw StateError('File bị chặn trong test: $path'),
          };
          return Zone.root.run(() => File(target));
        },
      );

  Future<String?> setup(
      Future<({String domain, String? warning})> Function() call) async {
    final result = await isolated(call);
    expect(result.domain, domain);
    expect(await conf.readAsString(), contains(domain));
    return result.warning;
  }

  final operations = <String, Future<String?> Function()>{
    'setupOdoo': () => setup(() => NginxService.setupOdoo(
        subdomain: 'demo', httpPort: 8169, longpollingPort: 8172)),
    'setupGeneric': () =>
        setup(() => NginxService.setupGeneric(subdomain: 'demo', port: 3000)),
    'removeNginx': () async {
      // Đúng nội dung app tự ghi, nên conf bị xóa hẳn.
      await conf.writeAsString(
          NginxTemplates.genericConf(domain: domain, port: 3000));
      final removal = await isolated(() => NginxService.removeNginx('demo'));
      expect(await conf.exists(), isFalse);
      expect((removal.shared, removal.keptAs), (false, null));
      return removal.warning;
    },
  };

  List<String> kinds() => calls.map((c) => c.kind).toList();

  operations.forEach((name, run) {
    final removing = name == 'removeNginx';

    group(name, () {
      // Gỡ thì hosts phải đang có dòng của domain, nếu không chẳng có gì để sửa.
      setUp(() async {
        if (removing) await hosts.writeAsString('$otherLine$domainLine');
      });

      test('mọi bước thành công → warning null, conf đổi trước khi reload',
          () async {
        expect(await run(), isNull);

        expect(kinds(), ['hosts', 'reload']);
        expect(calls.last.command, 'exec nginx-test nginx -s reload');
        expect(calls.last.confExists, !removing);
        expect(await hosts.readAsString(),
            removing ? otherLine : '$otherLine$domainLine');
      });

      test('reload lỗi → không ném, warning chứa stderr', () async {
        reloadResult = _reloadFailed;

        expect(await run(), 'nginx reload: ${_reloadFailed.stderr}');
      });

      test('reload lỗi, stderr rỗng → warning chứa exit code', () async {
        reloadResult = const CommandResult(exitCode: 137, stdout: '', stderr: '');

        expect(await run(), 'nginx reload: exit code 137');
      });

      test('sửa hosts lỗi → warning, reload vẫn chạy', () async {
        runHosts = (_) async => _hostsFailed;

        expect(await run(), 'hosts: ${_hostsFailed.stderr}');
        expect(kinds(), ['hosts', 'reload']);
      });

      test('cả hai lỗi → warning nêu cả hai', () async {
        runHosts = (_) async => _hostsFailed;
        reloadResult = _reloadFailed;

        expect(
            await run(),
            'hosts: ${_hostsFailed.stderr}\n'
            'nginx reload: ${_reloadFailed.stderr}');
      });

      test('không đọc được hosts → không ném, warning, reload vẫn chạy',
          () async {
        await hosts.delete();

        expect(await run(),
            allOf(startsWith('hosts: '), contains(hosts.path)));
        expect(kinds(), ['reload']);
      });

      test('lệnh hosts ném lỗi → không ném, warning, reload vẫn chạy',
          () async {
        runHosts = (_) async => throw const FileSystemException('TEMP đầy');

        expect(await run(), allOf(startsWith('hosts: '), contains('TEMP đầy')));
        expect(kinds(), ['hosts', 'reload']);
      });

      test('lệnh hosts exit 0 nhưng hosts không đổi → warning, vẫn reload',
          () async {
        runHosts = (_) async => _ok;

        expect(
            await run(),
            matches(removing
                ? r'^hosts: \S+ still has an entry for demo\.x\.test$'
                : r'^hosts: \S+ still has no entry for demo\.x\.test$'));
        expect(kinds(), ['hosts', 'reload']);
      });

      test('hosts có byte không phải UTF-8 → vẫn sửa được, không cảnh báo',
          () async {
        final prefix = latin1.encode('# café ÿ\r\n');
        await hosts
            .writeAsBytes([...prefix, ...await hosts.readAsBytes()]);

        expect(await run(), isNull);
        expect(kinds(), ['hosts', 'reload']);
      });

      for (final line in [
        '127.0.0.1\tmy-demo.x.test',
        '127.0.0.1\tdemo.x.test.vn',
        '127.0.0.1\tdemo-x.test',
        '# 127.0.0.1\tdemo.x.test',
        '#127.0.0.1 demo.x.test',
        '127.0.0.1\tother.test # demo.x.test',
      ]) {
        test('hosts chỉ có "$line" → coi như chưa có domain', () async {
          await hosts.writeAsString('$line\n');

          expect(await run(), isNull);
          expect(kinds(), removing ? ['reload'] : ['hosts', 'reload']);
        });
      }

      for (final line in [
        '127.0.0.1\tdemo.x.test',
        '  ::1   demo.x.test  # ghi chú',
        '127.0.0.1 a.test demo.x.test b.test',
      ]) {
        test('hosts có "$line" → coi như đã có domain', () async {
          await hosts.writeAsString('$line\r\n');
          runHosts = (_) async => _hostsFailed;

          expect(await run(),
              removing ? 'hosts: ${_hostsFailed.stderr}' : isNull);
          expect(kinds(), removing ? ['hosts', 'reload'] : ['reload']);
        });
      }
    });
  });

  for (final name in ['setupOdoo', 'setupGeneric']) {
    test('$name: domain đã có trong hosts → chỉ reload, lỗi reload vẫn báo',
        () async {
      await hosts.writeAsString(domainLine);
      reloadResult = _reloadFailed;

      expect(await operations[name]!(), 'nginx reload: ${_reloadFailed.stderr}');
      expect(kinds(), ['reload']);
    });
  }

  group('lệnh hosts thật (osascript) trên file tạm', () {
    late Map<String, String> locale;

    setUp(() {
      // Môi trường tối giản như app mở từ Finder: không có LANG/LC_ALL.
      locale = {};
      runHosts = (args) async {
        const admin = ' with administrator privileges';
        expect(args, hasLength(2));
        expect(args.first, '-e');
        expect(args.last, contains('/etc/hosts'));
        expect(args.last, endsWith(admin));
        final script = args.last
            .replaceAll('/etc/hosts', hosts.path)
            .replaceFirst(admin, '');
        if (script.contains('/etc/') ||
            script.contains('administrator') ||
            !script.contains(tmp.path)) {
          throw StateError('Không dám chạy: $script');
        }
        final result = await Process.run('osascript', ['-e', script],
            environment: {'PATH': '/usr/bin:/bin', ...locale},
            includeParentEnvironment: false);
        return CommandResult(
          exitCode: result.exitCode,
          stdout: '${result.stdout}',
          stderr: '${result.stderr}'.trim(),
        );
      };
    });

    test('gỡ → chỉ xóa dòng chỉ có đúng domain đó', () async {
      const kept = '# demo.x.test\n'
          '#127.0.0.1\tdemo.x.test\n'
          '127.0.0.1\tlocalhost\n'
          '127.0.0.1\tmy-demo.x.test\n'
          '127.0.0.1\tdemo-x.test\n'
          '127.0.0.1\tdemo.x.test.vn\n'
          '127.0.0.1\tother.test # demo.x.test\n';
      await hosts.writeAsString('$domainLine$kept'
          '  ::1   demo.x.test  # ghi chú\n'
          '127.0.0.1 demo.x.test\r\n');

      expect(await operations['removeNginx']!(), isNull);
      expect(await hosts.readAsString(), kept);
    });

    test('gỡ khi domain nằm chung dòng với host khác → giữ dòng, cảnh báo',
        () async {
      const shared = '127.0.0.1\tdemo.x.test other.test\n';
      await hosts.writeAsString('$shared$domainLine');

      expect(await operations['removeNginx']!(),
          contains('still has an entry for demo.x.test'));
      expect(await hosts.readAsString(), shared);
    });

    for (final (name, env) in [
      ('locale trống', <String, String>{}),
      ('locale UTF-8', {'LC_ALL': 'en_US.UTF-8'}),
    ]) {
      test('gỡ khi hosts có byte không phải UTF-8 ($name) → byte còn nguyên',
          () async {
        locale = env;
        final kept = latin1.encode('# café ÿ\n127.0.0.1\tlocalhost\n');
        await hosts.writeAsBytes([...kept, ...utf8.encode(domainLine)]);

        expect(await operations['removeNginx']!(), isNull);
        expect(await hosts.readAsBytes(), kept);
      });
    }

    // Bug cũ: file không có newline cuối thì dòng mới dính vào dòng cuối.
    for (final (name, before, separator) in [
      ('có newline cuối', otherLine, ''),
      ('có CRLF cuối', '127.0.0.1\tlocalhost\r\n', ''),
      ('không có newline cuối', '127.0.0.1\tshop.test', '\n'),
      ('byte cuối không phải UTF-8, không newline', '# caf\u00e9', '\n'),
    ]) {
      test('thêm khi hosts $name → dòng cũ nguyên vẹn, thêm đúng một dòng',
          () async {
        locale = {'LC_ALL': 'en_US.UTF-8'};
        await hosts.writeAsBytes(latin1.encode(before));

        expect(await operations['setupOdoo']!(), isNull);
        expect(latin1.decode(await hosts.readAsBytes()),
            '$before$separator$domainLine');
      });
    }
  }, skip: Platform.isMacOS ? false : 'osascript chỉ có trên macOS');
}
