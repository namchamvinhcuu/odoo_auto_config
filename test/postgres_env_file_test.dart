// Regression test for Q3/C19: the user and password were written into `.env` as they
// are, and Compose read `$x` as a variable, ` #` as a comment and quotes as delimiters:
// the container got another password than the one on the screen.
//
// `docker compose config` is real. It only reads the two files; DOCKER_HOST points
// nowhere, so it cannot reach a daemon. HOME is the temp folder.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/templates/postgres_templates.dart';
import 'package:path/path.dart' as p;

/// What the user types → how `.env` holds it.
const _values = {
  r'plain': r'"plain"',
  r'$': r'"\$"',
  r'$$': r'"\$\$"',
  r'a$HOME': r'"a\$HOME"',
  r'${X}': r'"\${X}"',
  r'${X:-y}': r'"\${X:-y}"',
  r'\$x': r'"\\\$x"',
  r'a #b': r'"a #b"',
  r'#': r'"#"',
  r"'": r'''"'"''',
  r"'a'": r'''"'a'"''',
  r'"': r'"\""',
  r'"a"': r'"\"a\""',
  r'a\': r'"a\\"',
  r'a\\': r'"a\\\\"',
  r'a\n\t\r': r'"a\\n\\t\\r"',
  r'\"': r'"\\\""',
  r' a  b ': r'" a  b "',
  r'a=b=c': r'"a=b=c"',
  r'a:b, {c}': r'"a:b, {c}"',
  r'`id` $(id)': r'"`id` \$(id)"',
  'mật khẩu': '"mật khẩu"',
};

void main() {
  late String temp;

  setUp(() {
    final created = Directory.systemTemp.createTempSync('pg_env_');
    addTearDown(() => created.deleteSync(recursive: true));
    temp = created.resolveSymbolicLinksSync();
  });

  ProcessResult compose(List<String> args) => Process.runSync(
        'docker',
        ['compose', ...args],
        workingDirectory: temp,
        includeParentEnvironment: false,
        environment: {
          'PATH': Platform.environment['PATH'] ?? '',
          'HOME': temp,
          // A value that is read as a variable must not look right by accident.
          'X': 'expanded',
          'DOCKER_HOST': 'unix://${p.join(temp, 'no-docker.sock')}',
        },
        stdoutEncoding: utf8,
        stderrEncoding: utf8,
      );

  bool hasCompose() {
    try {
      return compose(['version']).exitCode == 0;
    } on ProcessException {
      return false;
    }
  }

  /// The environment of the container, as Compose would create it.
  Map<String, String> containerEnvironment() {
    final result = compose(['config', '--format', 'json']);
    expect(result.exitCode, 0, reason: '${result.stderr}');
    expect(result.stderr, isEmpty);
    final service = ((jsonDecode(result.stdout as String) as Map)['services']
        as Map)['postgres_db'] as Map;
    expect(service['container_name'], PostgresTemplates.containerName);
    expect((service['ports'] as List).single,
        allOf(containsPair('published', '5433'), containsPair('target', 5432)));
    return {
      // `config` prints a file that Compose can read again, so `$` is `$$` in it.
      for (final MapEntry(:key, :value)
          in (service['environment'] as Map).entries)
        key as String: (value as String).replaceAll(r'$$', r'$'),
    };
  }

  _values.forEach((typed, written) {
    test('Compose gives the container exactly: $typed', () {
      final env = PostgresTemplates.envFile(
          user: typed, password: typed, hostPort: 5433);
      File(p.join(temp, '.env')).writeAsStringSync(env);
      File(p.join(temp, 'docker-compose.yml'))
          .writeAsStringSync(PostgresTemplates.dockerCompose());

      if (hasCompose()) {
        expect(
            containerEnvironment(),
            allOf(
              containsPair('POSTGRES_USER', typed),
              containsPair('POSTGRES_PASSWORD', typed),
              containsPair('POSTGRES_DB', 'postgres'),
            ));
      } else {
        // ignore: avoid_print
        print('No docker compose here: only the text of .env was checked.');
      }
      expect(
          const LineSplitter().convert(env),
          containsAllInOrder([
            'POSTGRES_USER=$written',
            'POSTGRES_PASSWORD=$written',
          ]));
    });
  });
}
