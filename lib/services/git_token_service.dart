import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as p;

/// Resolves the GitHub token a project's `git-repositories` script uses.
///
/// New scripts do not embed a token: they `source ~/.secrets/github.env` and
/// read `GITHUB_TOKEN`. Old scripts carry a literal `TOKEN="ghp_..."`, which is
/// still honoured so existing projects keep working.
class GitTokenService {
  /// `~/.secrets/github.env` (`%USERPROFILE%` on Windows).
  static String get envFilePath {
    final home = Platform.environment['HOME'] ??
        Platform.environment['USERPROFILE'] ??
        '';
    return p.join(home, '.secrets', 'github.env');
  }

  /// Extracts `GITHUB_TOKEN` from env-file [content]
  /// (`KEY=value`, optional `export`, optional quotes). Null when absent/empty.
  /// Only `[ \t]` around `=` — `\s` would cross a line break and make an empty
  /// `GITHUB_TOKEN=` swallow the NEXT line (another service's secret). The last
  /// assignment wins, like `source` does in the generated script.
  static String? parseEnvToken(String content) {
    final matches = RegExp(
      r'''^[ \t]*(?:export[ \t]+)?GITHUB_TOKEN[ \t]*=[ \t]*(?:"([^"\r\n]*)"|'([^'\r\n]*)'|([^\s#\r\n]*))''',
      multiLine: true,
    ).allMatches(content);
    final m = matches.isEmpty ? null : matches.last;
    final token = (m?.group(1) ?? m?.group(2) ?? m?.group(3) ?? '').trim();
    return token.isEmpty ? null : token;
  }

  static Future<String?> readEnvFileToken([String? path]) async {
    try {
      final file = File(path ?? envFilePath);
      if (!await file.exists()) return null;
      return parseEnvToken(await file.readAsString());
    } on FileSystemException {
      return null;
    }
  }

  /// A literal token written into the script (`TOKEN="ghp_..."`); null for an
  /// env reference (`TOKEN="${GITHUB_TOKEN:-}"`), a placeholder or no token.
  static String? literalScriptToken(String script) {
    final m = RegExp(r'''^\s*\$?TOKEN\s*=\s*"([^"]*)"''', multiLine: true)
        .firstMatch(script);
    final value = (m?.group(1) ?? '').trim();
    if (value.isEmpty || value.contains(r'$') || value == 'YOUR_GITHUB_TOKEN') {
      return null;
    }
    return value;
  }

  /// Environment that authenticates ONE git command over https (git >= 2.31,
  /// `GIT_CONFIG_COUNT`): pass it as `runGit(..., environment: authEnv(t))`.
  /// The token never goes into a remote URL (it would land in `.git/config`
  /// and in logs) NOR into argv (argv is readable by `ps`; a base64 header in
  /// `-c http.extraheader=...` is just as visible) — only into the environment
  /// of that one process. Verified against a private repo with
  /// `credential.helper` disabled: no header -> exit 128, with it -> exit 0.
  static Map<String, String> authEnv(String token) => {
        'GIT_CONFIG_COUNT': '1',
        'GIT_CONFIG_KEY_0': 'http.extraheader',
        'GIT_CONFIG_VALUE_0': 'Authorization: Basic '
            '${base64Encode(utf8.encode('x-access-token:$token'))}',
      };

  /// Token the script would use: its literal token, else the env file's.
  /// Null when neither exists — callers fall back to the default git account.
  static Future<String?> resolveScriptToken(String script,
      {String? envFile}) async {
    return literalScriptToken(script) ?? await readEnvFileToken(envFile);
  }
}
