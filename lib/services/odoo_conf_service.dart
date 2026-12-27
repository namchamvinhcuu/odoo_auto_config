import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:odoo_auto_config/services/odoo_launch_config_service.dart';
import 'package:odoo_auto_config/services/platform_service.dart';

/// What [OdooConfService.updatePorts] could apply.
class OdooPortUpdate {
  /// The conf has a line for this port (and it now carries the new value).
  final bool http;
  final bool longpolling;

  /// Set when the server starts with a conf outside the project folder. Such a
  /// conf may be shared by several projects, so it is not edited.
  final String? outsideConf;

  /// HTTP port fixed by launch.json's arguments, which wins over the conf.
  final int? launchHttpPort;

  /// Same as [launchHttpPort], for the longpolling port.
  final int? launchLongpollingPort;

  const OdooPortUpdate({
    this.http = false,
    this.longpolling = false,
    this.outsideConf,
    this.launchHttpPort,
    this.launchLongpollingPort,
  });
}

/// The Postgres server a project connects to.
class OdooDbServer {
  final String host;

  /// Null when the project has no odoo.conf.
  final int? port;
  final String user;

  /// Password given in launch.json; one in the conf is left to Odoo.
  final String? password;

  const OdooDbServer({
    this.host = '',
    this.port,
    this.user = 'odoo',
    this.password,
  });

  /// Options that make Odoo connect to exactly this server.
  List<String> get args => [
        '--db_host=${host.isEmpty ? 'localhost' : host}',
        if (port != null) '--db_port=$port',
        '--db_user=$user',
        if (password != null) '--db_password=$password',
      ];

  /// Without a host, Odoo connects through a Unix socket.
  bool get usesSocket =>
      host.startsWith('/') ||
      (host.isEmpty && port != null && !PlatformService.isWindows);

  bool get isLocal =>
      const {'', 'localhost', '127.0.0.1', '::1'}.contains(host.toLowerCase());
}

/// What [OdooConfService.setDatabase] did.
enum OdooDbUpdate {
  noConf,
  updated,

  /// The conf was updated, but options of launch.json win over it.
  fixedByLaunchJson,

  /// The conf has neither a `db_name` nor a `dbfilter` line.
  lineMissing,

  /// The conf is outside the project folder and was not edited.
  outsideProject,
}

/// Reads and edits the odoo.conf a project's server starts with.
class OdooConfService {
  static const _defaultPostgresPort = 5432;

  static final _dbNameLine =
      RegExp(r'^([ \t]*db_name[ \t]*[=:][ \t]*).*$',
          multiLine: true, caseSensitive: false);
  static final _dbFilterLine =
      RegExp(r'^([ \t]*dbfilter[ \t]*[=:][ \t]*).*$',
          multiLine: true, caseSensitive: false);

  /// Value of the first of [keys] in [content]. Odoo reads `False` as not set.
  static String? _value(String content, String keys) {
    // [ \t] and not \s: an empty value must not take the next line's.
    final value = RegExp('^[ \\t]*(?:$keys)[ \\t]*[=:][ \\t]*(.*)\$',
            multiLine: true, caseSensitive: false)
        .firstMatch(content)
        ?.group(1)
        ?.trim();
    return value == null ||
            const {'', 'false', 'none'}.contains(value.toLowerCase())
        ? null
        : value;
  }

  /// Throws when the conf named by launch.json cannot be read.
  static Future<OdooDbServer> dbServer(OdooLaunchConfig launch) async {
    final confPath = launch.confPath;
    final content =
        confPath == null ? '' : await File(confPath).readAsString();
    // Options of launch.json win over the conf.
    String? option(String key, [String? short]) =>
        OdooLaunchConfigService.argValue(launch.args, ['--$key', ?short]);

    final portText = option('db_port') ?? _value(content, 'db_port');
    final port = portText == null
        ? (confPath == null ? null : _defaultPostgresPort)
        : int.tryParse(portText);
    if (portText != null && port == null) {
      throw FormatException('db_port is not a number', portText);
    }
    return OdooDbServer(
      host: option('db_host') ?? _value(content, 'db_host') ?? '',
      port: port,
      user: option('db_user', '-r') ?? _value(content, 'db_user') ?? 'odoo',
      password: option('db_password', '-w'),
    );
  }

  /// The ports the project's server listens on; null for one that is not set.
  /// Throws when launch.json names a conf that cannot be read.
  static Future<({int? http, int? longpolling})> readPorts(
      String projectPath) async {
    final launch = await OdooLaunchConfigService.resolve(projectPath);
    final confPath = launch.confPath;
    final content =
        confPath == null ? '' : await File(confPath).readAsString();
    int? port(String keys) => int.tryParse(_value(content, keys) ?? '');
    return (
      http: OdooLaunchConfigService.httpPortFromArgs(launch.args) ??
          port('http_port'),
      longpolling:
          OdooLaunchConfigService.longpollingPortFromArgs(launch.args) ??
              port('longpolling_port|gevent_port'),
    );
  }

  /// Makes [dbName] the database of the project's server.
  static Future<OdooDbUpdate> setDatabase(
      String projectPath, String dbName) async {
    final launch = await OdooLaunchConfigService.resolve(projectPath);
    if (launch.confPath == null) return OdooDbUpdate.noConf;
    final path = p.normalize(launch.confPath!);
    if (!p.isWithin(projectPath, path)) return OdooDbUpdate.outsideProject;
    final file = File(path);
    final content = await file.readAsString();
    if (!_dbNameLine.hasMatch(content) && !_dbFilterLine.hasMatch(content)) {
      return OdooDbUpdate.lineMissing;
    }
    final updated = content
        .replaceFirstMapped(_dbNameLine, (m) => '${m[1]}$dbName')
        .replaceFirstMapped(_dbFilterLine, (m) => '${m[1]}^$dbName.*\$');
    if (updated != content) await file.writeAsString(updated);
    final fixedDb =
        OdooLaunchConfigService.argValue(launch.args, ['--database', '-d']);
    final fixedFilter =
        OdooLaunchConfigService.argValue(launch.args, ['--db-filter']);
    return (fixedDb ?? dbName) != dbName || fixedFilter != null
        ? OdooDbUpdate.fixedByLaunchJson
        : OdooDbUpdate.updated;
  }

  // Anchored to the line start so `;`/`#` commented lines never match.
  static final _httpPortLine =
      RegExp(r'^([ \t]*http_port[ \t]*[=:][ \t]*)\d+', multiLine: true);
  static final _lpPortLine = RegExp(
      r'^([ \t]*(?:longpolling_port|gevent_port)[ \t]*[=:][ \t]*)\d+',
      multiLine: true);

  /// Write both ports into the project's odoo.conf, keeping whichever
  /// longpolling key it already uses (gevent_port on newer Odoo versions).
  /// A port without a line is not written.
  ///
  /// Returns null when the project has no odoo.conf. Throws when launch.json
  /// names one that cannot be read.
  static Future<OdooPortUpdate?> updatePorts(
    String projectPath, {
    required int httpPort,
    required int longpollingPort,
  }) async {
    final launch = await OdooLaunchConfigService.resolve(projectPath);
    if (launch.confPath == null) return null;
    final launchHttpPort = OdooLaunchConfigService.httpPortFromArgs(launch.args);
    final launchLongpollingPort =
        OdooLaunchConfigService.longpollingPortFromArgs(launch.args);

    final path = p.normalize(launch.confPath!);
    if (!p.isWithin(projectPath, path)) {
      return OdooPortUpdate(
        outsideConf: path,
        launchHttpPort: launchHttpPort,
        launchLongpollingPort: launchLongpollingPort,
      );
    }
    final file = File(path);
    final content = await file.readAsString();
    final updated = content
        .replaceAllMapped(_httpPortLine, (m) => '${m[1]}$httpPort')
        .replaceAllMapped(_lpPortLine, (m) => '${m[1]}$longpollingPort');
    if (updated != content) await file.writeAsString(updated);
    return OdooPortUpdate(
      http: _httpPortLine.hasMatch(content),
      longpolling: _lpPortLine.hasMatch(content),
      launchHttpPort: launchHttpPort,
      launchLongpollingPort: launchLongpollingPort,
    );
  }
}
