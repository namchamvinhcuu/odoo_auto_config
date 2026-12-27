import 'dart:io';
import 'package:odoo_auto_config/services/odoo_conf_service.dart';
import 'package:odoo_auto_config/services/odoo_launch_config_service.dart';
import 'package:odoo_auto_config/services/postgres_service.dart';

/// Odoo could not open the database that was just prepared for it.
class OdooDatabaseUnreachableException implements Exception {
  final String reason;

  const OdooDatabaseUnreachableException(this.reason);

  @override
  String toString() => 'Odoo cannot open the database: $reason';
}

/// The project's port leads to another server than the container, and that one
/// has a database with the same name and data in it.
class OtherServerDatabaseException implements Exception {
  final String name;
  final int port;

  const OtherServerDatabaseException(this.name, this.port);

  @override
  String toString() => 'Port $port leads to another server that has $name';
}

/// Looks at a database through the connection Odoo itself will use. The port of
/// the container can lead to another server, such as one installed on this
/// machine or an SSH tunnel, whose data `-i base` would overwrite.
class OdooDatabaseCheck {
  static const _passwordVariable = 'OAC_DB_PASSWORD'; // secret-allow: a name

  /// Connects like `connection_info_for` in odoo/sql_db.py.
  static const _script = '''
import configparser, os, sys
import psycopg2
conf, host, port, user, name, sql = sys.argv[1:]
parser = configparser.RawConfigParser()
try:
    parser.read([conf])
except Exception as e:
    # The text of the error quotes lines of the file, such as the password.
    sys.exit('cannot read odoo.conf (%s)' % type(e).__name__)
info ={'host': host, 'port': port, 'user': user, 'dbname': name}
for key in ('password', 'sslmode'):
    value = parser.get('options', 'db_' + key, fallback='')
    if value and value.lower() != 'false':
        info[key] = value
if os.environ.get('$_passwordVariable'):
    info['password'] = os.environ['$_passwordVariable']
try:
    connection = psycopg2.connect(connect_timeout=10, **info)
    cursor = connection.cursor()
    cursor.execute(sql)
except psycopg2.Error as e:
    # One line per address of the host; the last one tells the real reason.
    lines = [line for line in str(e).splitlines() if 'failed:' in line]
    sys.exit((lines or [str(e)])[-1].strip())
print('tables=%d' % cursor.fetchone()[0])
''';

  /// For a database that is empty in its container. Throws
  /// [OtherServerDatabaseException] when [name] holds tables, and
  /// [OdooDatabaseUnreachableException] when that cannot be told.
  static Future<void> requireEmpty(
      OdooLaunchConfig launch, OdooDbServer server, String name) async {
    final ProcessResult result;
    try {
      result = await Process.run(
        launch.python!,
        [
          '-c', _script, //
          launch.confPath!,
          server.host.isEmpty ? 'localhost' : server.host,
          '${server.port}', server.user, name,
          PostgresService.userTableCount,
        ],
        environment: {_passwordVariable: ?server.password},
        // The script has several lines, which cmd.exe would cut.
        runInShell: false,
      ).timeout(const Duration(seconds: 30));
    } on ProcessException catch (e) {
      throw OdooDatabaseUnreachableException(e.message);
    } catch (e) {
      throw OdooDatabaseUnreachableException(e.toString());
    }
    final output = result.stdout.toString().trim();
    if (result.exitCode != 0 || !output.startsWith('tables=')) {
      final error = result.stderr.toString().trim();
      throw OdooDatabaseUnreachableException(error.isEmpty
          ? 'exit code ${result.exitCode}'
          : error.split('\n').last.trim());
    }
    if (output != 'tables=0') {
      throw OtherServerDatabaseException(name, server.port!);
    }
  }
}
