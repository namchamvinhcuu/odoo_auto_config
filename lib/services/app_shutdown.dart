import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:odoo_auto_config/services/instance_service.dart';
import 'package:odoo_auto_config/services/storage_service.dart';

/// The one way out of the app: window close, Cmd+Q, quit-all and update.
///
/// `exit` disposes nothing, so the Odoo servers and pending config saves have to
/// be dealt with first. Every wait is bounded: the app is gone after 5 seconds.
class AppShutdown {
  /// Stops the Odoo servers this window started. Set in `main`.
  static Future<void> Function() stopServers = () async {};

  @visibleForTesting
  static void Function(int code) exitApp = exit;

  static Future<void>? _running;

  /// Several exit paths may call this at once: they share one shutdown.
  static Future<void> run() => _running ??= _run();

  @visibleForTesting
  static void reset() => _running = null;

  static Future<void> _run() async {
    final elapsed = Stopwatch()..start();
    Future<void> step(
        String name, Duration until, Future<void> Function() action) async {
      try {
        await action().timeout(until - elapsed.elapsed);
      } catch (e) {
        debugPrint('[AppShutdown] $name: $e');
      }
    }

    await step('stop servers', const Duration(seconds: 3), stopServers);
    await step('config saves', const Duration(milliseconds: 4500),
        StorageService.pendingSaves);
    await step(
        'instance cleanup', const Duration(seconds: 5), InstanceService.cleanup);
    exitApp(0);
  }
}
