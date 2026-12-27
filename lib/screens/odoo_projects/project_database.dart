import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:odoo_auto_config/l10n/app_localizations.dart';
import 'package:odoo_auto_config/services/odoo_conf_service.dart';
import 'package:odoo_auto_config/services/odoo_database_check.dart';
import 'package:odoo_auto_config/services/postgres_service.dart';

/// Message for a failure to reach the server of a project's database.
String databaseProblem(AppLocalizations l10n, Object error) => switch (error) {
      RemoteDbHostException(:final host) => l10n.dbHostRemote(host),
      NoPostgresContainerException(:final port?) =>
        l10n.noPostgresContainerOnPort(port),
      NoPostgresContainerException() => l10n.noPostgresContainer,
      DatabaseInUseException(:final name) => l10n.dbExistsNotEmpty(name),
      LocalSocketException() => l10n.dbHostNotSet,
      OtherServerDatabaseException(:final name, :final port) =>
        l10n.dbOnOtherServer(name, port),
      OdooDatabaseUnreachableException(:final reason) =>
        l10n.dbOdooCannotOpen(reason),
      DatabaseNameException() => l10n.dbNameInvalid,
      // toString() holds the whole command line, which may carry a password.
      ProcessException(:final message) => message,
      _ => error.toString(),
    };

/// Writes [dbName] into the project's odoo.conf. Returns a message for the user
/// when the server will not use it.
Future<String?> linkDatabase(
    AppLocalizations l10n, String projectPath, String dbName) async {
  try {
    return switch (await OdooConfService.setDatabase(projectPath, dbName)) {
      OdooDbUpdate.updated || OdooDbUpdate.noConf => null,
      OdooDbUpdate.fixedByLaunchJson => l10n.odooConfDbFixedByLaunchJson,
      OdooDbUpdate.lineMissing => l10n.odooConfDbLineMissing,
      OdooDbUpdate.outsideProject => l10n.odooConfDbOutsideProject,
    };
  } catch (e) {
    debugPrint('[linkDatabase] odoo.conf update failed for $projectPath: $e');
    return l10n.odooConfUpdateFailed(e.toString());
  }
}
