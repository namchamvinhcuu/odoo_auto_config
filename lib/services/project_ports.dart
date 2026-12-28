import 'package:flutter/foundation.dart';
import 'package:odoo_auto_config/models/project_info.dart';
import 'package:odoo_auto_config/services/nginx_conf.dart';
import 'package:odoo_auto_config/services/nginx_service.dart';
import 'package:odoo_auto_config/services/odoo_conf_service.dart';

/// Ports that Odoo or nginx use although the project has other ones. A port that
/// matches, or that cannot be read, is null.
class PortMismatch {
  /// 'Odoo' or 'Nginx'.
  final String place;
  final int? http;
  final int? longpolling;

  const PortMismatch(this.place, {this.http, this.longpolling});

  String get ports => [
        if (http != null) 'HTTP $http',
        if (longpolling != null) 'longpolling $longpolling',
      ].join(', ');
}

class ProjectPorts {
  /// Where the ports of [project] are not in use, for example because an earlier
  /// update failed. Never throws: what cannot be read is no mismatch.
  static Future<List<PortMismatch>> mismatches(ProjectInfo project) async {
    final found = <PortMismatch>[];
    void compare(String place, int? http, int? longpolling) {
      final wrongHttp = http == project.httpPort ? null : http;
      final wrongLp =
          longpolling == project.longpollingPort ? null : longpolling;
      if (wrongHttp != null || wrongLp != null) {
        found.add(PortMismatch(place, http: wrongHttp, longpolling: wrongLp));
      }
    }

    var odoo = (http: null as int?, longpolling: null as int?);
    try {
      odoo = await OdooConfService.readPorts(project.path);
      compare('Odoo', odoo.http, odoo.longpolling);
    } catch (e) {
      debugPrint('[ProjectPorts] Odoo ports of ${project.path}: $e');
    }
    if (!project.hasNginx) return found;
    try {
      final settings = await NginxService.loadSettings();
      final confDir = (settings['confDir'] ?? '').toString();
      if (confDir.isEmpty) return found;
      final nginx = await NginxService.parseOdooPorts(confDir,
          project.nginxSubdomain!, (settings['domainSuffix'] ?? '').toString());
      // Nginx is right to use the port of Odoo; then only Odoo is worth a line.
      compare(
        'Nginx',
        nginx.httpPort == odoo.http ? null : nginx.httpPort,
        nginx.lpPort == odoo.longpolling ? null : nginx.lpPort,
      );
    } catch (e) {
      debugPrint('[ProjectPorts] nginx ports of ${project.path}: $e');
    }
    return found;
  }

  /// The ports to write into the nginx conf of [project], or null when it has to
  /// stay as it is. Only a port that Odoo [taken] moves; for any other one nginx
  /// keeps its present port, else the site is down.
  static Future<({int http, int longpolling})?> forNginx(
    ProjectInfo project, {
    required ({bool http, bool longpolling}) taken,
    required ({bool http, bool longpolling}) changed,
  }) async {
    if (!(taken.http && changed.http) &&
        !(taken.longpolling && changed.longpolling)) {
      return null;
    }
    var present = (httpPort: null as int?, lpPort: null as int?);
    if (!taken.http || !taken.longpolling) {
      try {
        final settings = await NginxService.loadSettings();
        final conf = await NginxService.findConf(
            (settings['confDir'] ?? '').toString(),
            project.nginxSubdomain!,
            (settings['domainSuffix'] ?? '').toString());
        if (conf != null) {
          present = NginxConf.odooPorts(await conf.readAsString());
        } else if (!taken.http && changed.http ||
            !taken.longpolling && changed.longpolling) {
          return null; // a new conf would get a port Odoo does not use
        }
      } catch (e) {
        debugPrint('[ProjectPorts] nginx ports of ${project.path}: $e');
        return null;
      }
    }
    // A port that is not found in the conf is ignored or refused by the edit.
    return (
      http: taken.http ? project.httpPort : present.httpPort ?? project.httpPort,
      longpolling: taken.longpolling
          ? project.longpollingPort
          : present.lpPort ?? project.longpollingPort,
    );
  }
}
