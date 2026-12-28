import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:odoo_auto_config/services/update_service.dart';

class UpdateState {
  final UpdateInfo? info;
  final bool updating;

  const UpdateState({this.info, this.updating = false});

  bool get hasUpdate => info != null && info!.hasUpdate;
}

class UpdateNotifier extends Notifier<UpdateState> {
  @override
  UpdateState build() {
    Future.microtask(() async {
      try {
        await checkForUpdate();
      } catch (e) {
        // Nobody asked: often just offline.
        debugPrint('[Update] cannot check: $e');
      }
    });
    return const UpdateState();
  }

  /// True when there is a newer version. Throws when that cannot be found out.
  Future<bool> checkForUpdate() async {
    final info = await UpdateService.checkForUpdate();
    if (info.hasUpdate && !state.updating) state = UpdateState(info: info);
    return info.hasUpdate;
  }

  /// Closes the app when it works; throws when it does not.
  Future<void> performUpdate() async {
    final info = state.info;
    if (info == null || state.updating) return;
    state = UpdateState(info: info, updating: true);
    try {
      await UpdateService.install(info);
    } finally {
      state = UpdateState(info: info);
    }
  }

  void dismiss() {
    state = const UpdateState();
  }
}

final updateProvider =
    NotifierProvider<UpdateNotifier, UpdateState>(UpdateNotifier.new);
