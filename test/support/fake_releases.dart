// Thay cho GitHub trong các test cập nhật: một server trên máy này, mà `curl` thật của
// app hỏi tới. Không test nào ra mạng.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/services/update_service.dart';

class FakeReleases {
  FakeReleases._(this._server);

  final HttpServer _server;

  /// Trả lời của lần kiểm tra bản mới; null = [release].
  String? answer;
  int status = HttpStatus.ok;
  String version = '99.0.0';

  /// Bản phát hành có file cho mọi hệ điều hành.
  bool hasFiles = true;

  /// Nội dung file tải về; null = 404.
  String? app;

  /// Kích thước mà bản phát hành nói; null = của [app].
  int? size;

  /// Đóng kết nối khi mới gửi một phần của [app].
  bool breaksOff = false;

  /// Khác null = lần tải chờ ở đây.
  Completer<void>? hold;

  int checks = 0;
  int downloads = 0;

  String get _root => 'http://127.0.0.1:${_server.port}';

  static const page = 'https://example.invalid/releases/v99';

  String get release => jsonEncode({
        'tag_name': 'v$version',
        'html_url': page,
        'assets': [
          {'name': 'SHA256SUMS', 'browser_download_url': '$_root/sums'},
          if (hasFiles)
            for (final name in [
              'App.deb',
              'App.AppImage',
              'App-macOS.zip',
              'App.msix',
              'App.exe',
            ])
              {
                'name': name,
                'size': size ?? utf8.encode(app ?? 'gone').length,
                'browser_download_url': '$_root/$name',
              },
        ],
      });

  /// Từ giờ tới hết test, app hỏi server này. Gọi trong `setUp`.
  static Future<FakeReleases> start() async {
    final releases = FakeReleases._(await HttpServer.bind('127.0.0.1', 0));
    final apiUrl = UpdateService.apiUrl;
    UpdateService.apiUrl = '${releases._root}/latest';
    addTearDown(() async {
      UpdateService.apiUrl = apiUrl;
      await releases.stop();
    });
    releases._server.listen(releases._reply);
    return releases;
  }

  /// Không ai trả lời nữa, như khi mất mạng.
  Future<void> stop() => _server.close(force: true);

  Future<void> _reply(HttpRequest request) async {
    final response = request.response;
    if (request.uri.path == '/latest') {
      checks++;
      response
        ..statusCode = status
        ..write(answer ?? release);
      return response.close();
    }
    downloads++;
    await hold?.future;
    final bytes = utf8.encode(app ?? '');
    if (app == null) response.statusCode = HttpStatus.notFound;
    if (!breaksOff) {
      response.add(bytes);
      return response.close();
    }
    response.contentLength = bytes.length * 2;
    final socket = await response.detachSocket();
    socket.add(bytes);
    await socket.flush();
    socket.destroy();
  }
}
