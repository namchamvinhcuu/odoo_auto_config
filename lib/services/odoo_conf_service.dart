import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:odoo_auto_config/services/odoo_launch_config_service.dart';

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

/// Edits the odoo.conf a project's server starts with.
class OdooConfService {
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

    // `-c` may be relative to the project, the server's working directory.
    final path = p.normalize(p.join(projectPath, launch.confPath!));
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
