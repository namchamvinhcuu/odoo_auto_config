import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:odoo_auto_config/services/storage_service.dart';

/// Why the last config save failed; null when there is nothing to report.
class SaveErrorNotifier extends Notifier<Object?> {
  @override
  Object? build() {
    final source = StorageService.lastSaveError;
    void update() => state = source.value;
    source.addListener(update);
    ref.onDispose(() => source.removeListener(update));
    return source.value;
  }

  void dismiss() => StorageService.lastSaveError.value = null;
}

final saveErrorProvider =
    NotifierProvider<SaveErrorNotifier, Object?>(SaveErrorNotifier.new);
