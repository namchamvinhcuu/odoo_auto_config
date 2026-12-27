import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:odoo_auto_config/services/storage_service.dart';

class UnreadableConfigNotifier extends Notifier<UnreadableConfig?> {
  @override
  UnreadableConfig? build() {
    final source = StorageService.unreadableConfig;
    void update() => state = source.value;
    source.addListener(update);
    ref.onDispose(() => source.removeListener(update));
    return source.value;
  }

  /// Hides this report; an older copy that was moved aside is shown next. For a
  /// config still in place the source keeps its value: every read of the same
  /// broken file would otherwise bring the banner back.
  void dismiss() {
    final config = state;
    state = null;
    if (config != null && config.movedAside) {
      StorageService.dismissKeptCopy(config.path);
    }
  }
}

final unreadableConfigProvider =
    NotifierProvider<UnreadableConfigNotifier, UnreadableConfig?>(
        UnreadableConfigNotifier.new);
