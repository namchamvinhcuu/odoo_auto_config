// Tests cho GitHubApi.createOrgRepo — thay `curl -H 'Authorization: token ...'`
// (token nằm trong argv, `ps` thấy được) bằng dart:io HttpClient.
// Dùng HttpServer cục bộ (loopback, cổng ngẫu nhiên) qua `baseUrl`; không mạng
// thật, token giả `ghp_FAKE...`.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/services/github_api.dart';

class _Seen {
  String method = '';
  String path = '';
  HttpHeaders? headers;
  String body = '';
}

void main() {
  late HttpServer server;
  late _Seen seen;
  late int respStatus;
  late String respBody;
  late String baseUrl;

  setUp(() async {
    seen = _Seen();
    respStatus = 201;
    respBody = '{"id":1}';
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    baseUrl = 'http://${server.address.address}:${server.port}';
    unawaited(server.forEach((req) async {
      seen
        ..method = req.method
        ..path = req.uri.path
        ..headers = req.headers
        ..body = await utf8.decoder.bind(req).join();
      req.response
        ..statusCode = respStatus
        ..write(respBody);
      await req.response.close();
    }));
  });

  tearDown(() => server.close(force: true));

  test('sends POST /orgs/<org>/repos with token auth header and JSON body',
      () async {
    final r = await GitHubApi.createOrgRepo(
      token: 'ghp_FAKEtoken0001',
      org: 'acme-org',
      name: 'my_module',
      baseUrl: baseUrl,
    );

    expect(r.status, 201);
    expect(seen.method, 'POST');
    expect(seen.path, '/orgs/acme-org/repos');
    expect(seen.headers!.value(HttpHeaders.authorizationHeader),
        'token ghp_FAKEtoken0001');
    expect(seen.headers!.value(HttpHeaders.acceptHeader),
        'application/vnd.github.v3+json');
    expect(seen.headers!.value(HttpHeaders.userAgentHeader), 'odoo_auto_config');
    expect(seen.headers!.contentType?.mimeType, 'application/json');
    expect(jsonDecode(seen.body), {
      'name': 'my_module',
      'private': true,
      'auto_init': false,
    });
  });

  test('201 -> status 201 and the body verbatim', () async {
    respBody = '{"id":42,"full_name":"acme-org/my_module"}';

    final r = await GitHubApi.createOrgRepo(
        token: 'ghp_FAKE', org: 'acme-org', name: 'my_module', baseUrl: baseUrl);

    expect(r.status, 201);
    expect(r.body, '{"id":42,"full_name":"acme-org/my_module"}');
  });

  test('422 "already exists" is RETURNED verbatim, not thrown', () async {
    respStatus = 422;
    respBody =
        '{"message":"Repository creation failed.","errors":[{"message":"name already exists on this account"}]}';

    final r = await GitHubApi.createOrgRepo(
        token: 'ghp_FAKE', org: 'acme-org', name: 'dup', baseUrl: baseUrl);

    expect(r.status, 422);
    expect(r.body, respBody);
    expect(r.body, contains('already exists'));
  });

  test('other non-2xx (401, 500) are returned, not thrown', () async {
    for (final code in [401, 500]) {
      respStatus = code;
      respBody = '{"message":"err $code"}';
      final r = await GitHubApi.createOrgRepo(
          token: 'ghp_FAKE', org: 'o', name: 'n', baseUrl: baseUrl);
      expect(r.status, code);
      expect(r.body, '{"message":"err $code"}');
    }
  });

  test('empty response body is returned as empty string', () async {
    respStatus = 204;
    respBody = '';
    final r = await GitHubApi.createOrgRepo(
        token: 'ghp_FAKE', org: 'o', name: 'n', baseUrl: baseUrl);
    expect(r.status, 204);
    expect(r.body, '');
  });

  test('connection refused THROWS (SocketException) — caller must catch',
      () async {
    // Arrange: take a free port, then close it so nothing listens there.
    final probe = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final deadUrl = 'http://127.0.0.1:${probe.port}';
    await probe.close(force: true);

    // Act + Assert
    await expectLater(
      GitHubApi.createOrgRepo(
          token: 'ghp_FAKE', org: 'o', name: 'n', baseUrl: deadUrl),
      throwsA(isA<SocketException>()),
    );
  });
}
