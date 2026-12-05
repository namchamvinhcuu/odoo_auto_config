import 'dart:convert';
import 'dart:io';

/// Minimal GitHub REST calls made with `dart:io` — NOT a `curl` child process:
/// the token would sit in curl's argv, which `ps` shows to every local user.
class GitHubApi {
  /// `POST /orgs/{org}/repos` — creates a private, empty repository.
  /// Returns the HTTP status and raw body; the caller decides what 201/422
  /// mean. [baseUrl] exists for tests (local server), production uses GitHub.
  static Future<({int status, String body})> createOrgRepo({
    required String token,
    required String org,
    required String name,
    String baseUrl = 'https://api.github.com',
  }) async {
    final client = HttpClient();
    try {
      final req = await client.postUrl(Uri.parse('$baseUrl/orgs/$org/repos'));
      req.headers
        ..set(HttpHeaders.authorizationHeader, 'token $token')
        ..set(HttpHeaders.acceptHeader, 'application/vnd.github.v3+json')
        ..set(HttpHeaders.userAgentHeader, 'odoo_auto_config')
        ..contentType = ContentType.json;
      req.write(jsonEncode({
        'name': name,
        'private': true,
        'auto_init': false,
      }));
      final res = await req.close();
      final body = await res.transform(utf8.decoder).join();
      return (status: res.statusCode, body: body);
    } finally {
      client.close();
    }
  }
}
