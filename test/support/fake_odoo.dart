// Một "Odoo" giả là tiến trình thật: `config.python` là perl (có sẵn trên macOS và
// Linux), `odooBin` là một script trong thư mục tạm.
//
// ── An toàn ──
// Test chỉ thấy và chỉ giết tiến trình có đường dẫn thư mục tạm của chính nó trong
// dòng lệnh, và dọn hết trong `tearDown` kể cả khi test đỏ. Script tự thoát sau 60
// giây, phòng khi cả tiến trình test bị giết.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/services/odoo_launch_config_service.dart';
import 'package:path/path.dart' as p;

const perl = '/usr/bin/perl';

// Tùy chọn, dạng `tên=giá trị`:
//   term=ignore | term=<ms>  bỏ qua SIGTERM | thoát sạch sau từng ấy ms
//   listen=<port>            giữ port (worker cũng giữ, như Odoo prefork)
//   worker=ignore | worker=<ms>  tạo một worker, với SIGTERM như trên
//   respawn=1                nhận SIGTERM thì tạo thêm một worker rồi chạy tiếp
//   exit=<code>              in ra stderr rồi thoát
//   say=<dòng log>
const _script = r'''
use strict; use warnings; use IO::Socket::INET; use Time::HiRes qw(time);
my $dir = shift @ARGV;
my %o = map { my ($k, $v) = split /=/, $_, 2; ($k => $v) } @ARGV;
my $end = time() + 60;
my $stop;

sub touch {
  my $name = "$dir/$_[0]-$$";
  open(my $f, '>', $name) or die "$name: $!";
  close $f;
}

sub on_term {
  my $how = shift;
  $SIG{TERM} = $how eq 'ignore' ? 'IGNORE'
    : $how eq 'exit' ? 'DEFAULT'
    : sub { $stop ||= time() + $how / 1000 };
}

sub run {
  while (time() < $end) {
    select(undef, undef, undef, 0.02);
    if ($stop && time() >= $stop) { touch('clean'); exit 0; }
  }
  exit 0;
}

sub worker {
  my $how = shift;
  my $pid = fork();
  die "fork: $!" unless defined $pid;
  return if $pid;
  on_term($how);
  touch('worker');
  run();
}

my $socket;
if ($o{listen}) {
  $socket = IO::Socket::INET->new(LocalAddr => '127.0.0.1',
    LocalPort => $o{listen}, Listen => 100, ReuseAddr => 1) or die "bind: $!";
}
on_term($o{term} // 'exit');
$SIG{TERM} = sub { worker('ignore') } if $o{respawn};
worker($o{worker}) if $o{worker};
print STDERR "$o{say}\n" if $o{say};
if (defined $o{exit}) { print STDERR "boom\n"; exit $o{exit}; }
touch('server');
run();
''';

/// Chờ tới khi [done], hoặc báo lỗi sau [limit].
Future<void> waitFor(String what, bool Function() done,
    {Duration limit = const Duration(seconds: 15)}) async {
  final elapsed = Stopwatch()..start();
  while (!done()) {
    if (elapsed.elapsed > limit) fail('Chờ quá lâu: $what');
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

/// Một port đang trống.
Future<int> freePort() async {
  final socket = await ServerSocket.bind('127.0.0.1', 0);
  final port = socket.port;
  await socket.close();
  return port;
}

class FakeOdoo {
  /// Dùng lại thư mục của một `FakeOdoo` khác, thứ sẽ dọn nó.
  FakeOdoo.at(this.root) : script = p.join(root, 'odoo-bin');

  final String root;
  final String script;

  static Future<FakeOdoo> create() async {
    final temp = await Directory.systemTemp.createTemp('oac_fake_odoo_');
    final odoo = FakeOdoo.at(await temp.resolveSymbolicLinks());
    addTearDown(odoo._cleanUp);
    await File(odoo.script).writeAsString(_script);
    return odoo;
  }

  Future<void> _cleanUp() async {
    await waitFor('dọn các tiến trình của test', () {
      final left = alive();
      for (final pid in left) {
        Process.killPid(pid, ProcessSignal.sigkill);
      }
      return left.isEmpty;
    });
    await Directory(root).delete(recursive: true);
  }

  String project(String name) =>
      (Directory(p.join(root, name))..createSync()).path;

  List<String> args(String project, [List<String> options = const []]) =>
      [project, ...options];

  OdooLaunchConfig config(String project,
          {List<String> options = const [], int? port}) =>
      OdooLaunchConfig(
        python: perl,
        odooBin: script,
        args: args(project, options),
        httpPort: port,
        workingDirectory: project,
      );

  /// PID của mọi tiến trình đang chạy cho [project], hoặc cho cả test. Lấy từ `ps`
  /// nên thấy cả tiến trình vừa được tạo, chưa kịp ghi file đánh dấu nào.
  Set<int> alive([String? project]) {
    // `-ww`: không cắt ngắn dòng lệnh.
    final result = Process.runSync('ps', ['-Aww', '-o', 'pid=,command=']);
    if (result.exitCode != 0) throw StateError('ps: ${result.stderr}');
    final marker = project == null ? '$root/' : '$script $project';
    return {
      for (final line in (result.stdout as String).split('\n'))
        if ('$line '.contains(project == null ? marker : '$marker '))
          int.parse(line.trim().split(' ').first),
    };
  }

  Set<int> _marked(String project, String mark) => {
        for (final file in Directory(project).listSync())
          if (p.basename(file.path).startsWith('$mark-'))
            int.parse(p.basename(file.path).substring(mark.length + 1)),
      };

  /// Các server, worker đã khởi động xong, kể cả cái đã chết.
  Set<int> servers(String project) => _marked(project, 'server');
  Set<int> workers(String project) => _marked(project, 'worker');

  /// Các tiến trình đã tự thoát sau SIGTERM, chưa cần tới SIGKILL.
  Set<int> clean(String project) => _marked(project, 'clean');

  Future<void> waitUp(String project, int pid) =>
      waitFor('server $pid khởi động', () => servers(project).contains(pid));

  Future<void> waitDead([String? project]) => waitFor(
      'mọi tiến trình đã chết', () => alive(project).isEmpty,
      limit: const Duration(seconds: 5));
}
