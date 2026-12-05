import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

/// Odoo versions the app can create profiles / clone source / scaffold for.
/// The upper bound follows Odoo's yearly October release (17 = 2023,
/// 18 = 2024, 19 = 2025, 20 = 2026 ...), so a new major shows up by itself.
class OdooVersions {
  static const int oldest = 14;

  /// Floor for [latestFor] — guards against a wrong system clock.
  static const int _knownLatest = 20;

  static int latestFor(DateTime now) {
    final byDate = now.year - (now.month >= 10 ? 2006 : 2007);
    return byDate > _knownLatest ? byDate : _knownLatest;
  }

  /// First version whose odoo.conf takes `gevent_port`. Checked against
  /// `odoo/tools/config.py` of every branch on GitHub (2026-12-05): 14-15 only
  /// `longpolling_port`; 16-17 both (`longpolling_port` = deprecated alias that
  /// logs a warning at every start); 18+ only `gevent_port` (the old key is
  /// gone). So 16+ gets the new key, 14-15 keep the old one.
  static const int geventPortSinceVersion = 16;

  /// odoo.conf key that carries the gevent/websocket port for [version].
  static String portKeyFor(int version) =>
      version >= geventPortSinceVersion ? 'gevent_port' : 'longpolling_port';

  static List<int> get supported => [
        for (var v = oldest; v <= latestFor(DateTime.now()); v++) v,
      ];
}

/// Spacing constants used throughout the app
class AppSpacing {
  static const double xxs = 2;
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 20;
  static const double xxl = 24;
  static const double xxxl = 32;

  // Common EdgeInsets
  static const screenPadding = EdgeInsets.all(xxl);
  static const cardPadding = EdgeInsets.all(lg);
  static const dialogPadding = EdgeInsets.all(xxl);
  static const chipPadding = EdgeInsets.symmetric(horizontal: md, vertical: sm);
}

/// Font size constants
class AppFontSize {
  static const double xs = 11;
  static const double sm = 12;
  static const double md = 13;
  static const double lg = 16;
  static const double xl = 17;
  static const double xxl = 18;
  static const double title = 28;
}

/// Icon size constants
class AppIconSize {
  static const double sm = 14;
  static const double md = 16;
  static const double statusIcon = 18;
  static const double lg = 24;
  static const double xl = 28;
  static const double xxl = 40;
  static const double xxxl = 48;
  static const double feature = 64;
}

/// Border radius constants
class AppRadius {
  static const double sm = 4;
  static const double md = 8;
  static const double lg = 12;
  static const double xl = 24;

  static final smallBorderRadius = BorderRadius.circular(sm);
  static final mediumBorderRadius = BorderRadius.circular(md);
  static final largeBorderRadius = BorderRadius.circular(lg);
  static final circularBorderRadius = BorderRadius.circular(xl);
}

/// Dialog dimension constants
class AppDialog {
  static const double widthSm = 500;
  static const double widthMd = 700;
  static const double widthLg = 800;
  static const double widthXl = 900;

  static const double heightSm = 400;
  static const double heightMd = 450;
  static const double heightLg = 700;
  static const double heightXl = 750;

  // Container heights for lists and log outputs
  static const double listHeightSm = 120;
  static const double listHeight = 150;
  static const double logHeightSm = 180;
  static const double logHeightMd = 200;
  static const double logHeightLg = 250;
  static const double logHeightXl = 350;

  /// Max height for dialog content area (70% of screen height).
  static double contentMaxHeight(BuildContext context) =>
      MediaQuery.of(context).size.height * 0.7;

  /// Show a draggable dialog that cannot be dismissed by tapping outside.
  ///
  /// ESC is allowed by default. When the dialog is running a process, call
  /// `context.setDialogRunning(true)` (and `false` when done) — this blocks
  /// ESC and automatically disables [closeButton]. All centralized in one
  /// place so dialogs do not need their own `PopScope` wrapper.
  static Future<T?> show<T>({
    required BuildContext context,
    required Widget Function(BuildContext) builder,
  }) {
    final controller = _DialogProcessController();
    return showDialog<T>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => _DialogProcessScope(
        notifier: controller,
        child: AnimatedBuilder(
          animation: controller,
          builder: (_, __) => PopScope(
            canPop: !controller.running,
            child: CallbackShortcuts(
              bindings: <ShortcutActivator, VoidCallback>{
                const SingleActivator(LogicalKeyboardKey.escape): () {
                  if (!controller.running && Navigator.canPop(ctx)) {
                    Navigator.pop(ctx);
                  }
                },
              },
              child: Focus(
                autofocus: true,
                child: _DraggableDialog(child: builder(ctx)),
              ),
            ),
          ),
        ),
      ),
    ).whenComplete(controller.dispose);
  }

  /// Red X close button for dialog title rows.
  /// Use in title Row: `[...other widgets, const Spacer(), AppDialog.closeButton(context)]`
  ///
  /// Auto-disabled while the enclosing dialog is marked running via
  /// `context.setDialogRunning(true)`. Pass [enabled] to override manually.
  static Widget closeButton(
    BuildContext context, {
    VoidCallback? onClose,
    bool? enabled,
  }) {
    final scope = context
        .dependOnInheritedWidgetOfExactType<_DialogProcessScope>();
    if (scope == null || enabled != null) {
      return _renderCloseButton(
        context,
        enabled: enabled ?? true,
        onClose: onClose,
      );
    }
    return AnimatedBuilder(
      animation: scope.notifier!,
      builder: (ctx, _) => _renderCloseButton(
        ctx,
        enabled: !scope.notifier!.running,
        onClose: onClose,
      ),
    );
  }

  static Widget _renderCloseButton(
    BuildContext context, {
    required bool enabled,
    VoidCallback? onClose,
  }) {
    return IconButton(
      onPressed: enabled ? (onClose ?? () => Navigator.pop(context)) : null,
      icon: const Icon(Icons.close, color: Colors.white, size: AppIconSize.md),
      style: IconButton.styleFrom(
        backgroundColor: enabled ? Colors.red : Colors.grey,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.sm),
        ),
        minimumSize: const Size(AppIconSize.xl, AppIconSize.xl),
        padding: EdgeInsets.zero,
      ),
      tooltip: 'Close',
    );
  }
}

/// Signal whether the enclosing dialog is running a process.
///
/// Blocks ESC and disables [AppDialog.closeButton] while true. Safe to call
/// outside an [AppDialog.show] context — it becomes a no-op.
///
/// Uses `getInheritedWidgetOfExactType` (not `dependOn...`) so callers do not
/// register as dependents. This means it is safe to call from `initState`,
/// and the caller does not rebuild when the scope's value changes — which is
/// the right behavior for a fire-and-forget setter.
extension DialogProcessContextX on BuildContext {
  void setDialogRunning(bool running) {
    final scope = getInheritedWidgetOfExactType<_DialogProcessScope>();
    scope?.notifier?.setRunning(running);
  }

  /// Whether the enclosing dialog is currently running a process.
  /// Returns `false` if called outside [AppDialog.show].
  bool get isDialogRunning =>
      getInheritedWidgetOfExactType<_DialogProcessScope>()
          ?.notifier
          ?.running ??
      false;

  /// Run [task] with the dialog marked as running; automatically release
  /// on completion (success or failure). Avoids forgetting `setDialogRunning(false)`.
  Future<T> runDialogProcess<T>(Future<T> Function() task) async {
    setDialogRunning(true);
    try {
      return await task();
    } finally {
      setDialogRunning(false);
    }
  }
}

class _DialogProcessController extends ChangeNotifier {
  bool _running = false;
  bool get running => _running;
  void setRunning(bool v) {
    if (_running == v) return;
    _running = v;
    // Defer notification if called during build (e.g. from initState) so we
    // don't `markNeedsBuild` on ancestors mid-frame.
    final phase = SchedulerBinding.instance.schedulerPhase;
    if (phase == SchedulerPhase.persistentCallbacks ||
        phase == SchedulerPhase.midFrameMicrotasks) {
      SchedulerBinding.instance.addPostFrameCallback((_) => notifyListeners());
    } else {
      notifyListeners();
    }
  }
}

class _DialogProcessScope
    extends InheritedNotifier<_DialogProcessController> {
  const _DialogProcessScope({
    required _DialogProcessController super.notifier,
    required super.child,
  });
}

/// Icons for git/action buttons — consistent across all views
class GitActionIcons {
  static const IconData pull = Icons.download;
  static const IconData commit = Icons.commit;
  static const IconData push = Icons.commit;
  static const IconData pr = Icons.merge;
  static const IconData prBar = Icons.merge_type;
  static const IconData publish = Icons.cloud_upload;
  static const IconData delete = Icons.delete_outline;
  static const IconData branch = Icons.account_tree;
  static const IconData refresh = Icons.refresh;
}

/// Colors for git/action buttons — consistent across all views
class GitActionColors {
  static const Color pull = Colors.blue;
  static const Color commit = Colors.orange;
  static const Color push = Colors.orange;
  static const Color pr = Colors.purpleAccent;
  static const Color publish = Colors.green;
  static const Color delete = Colors.red;
  static const Color refresh = Colors.teal;
}

/// Glyphs + colors for the repo sync badges shown next to a branch name.
///
/// The three states MUST stay visually distinct. "changed" and "ahead" both used
/// `↑` once, so a repo whose only pending work was an unpushed commit looked
/// identical to one with dirty files — that is why "ahead" is an icon, not an
/// arrow. Keep `changed` as `↑`: users already read it that way.
///
/// Do not reuse [GitActionIcons.push] for "ahead" — it is `Icons.commit`, the
/// same glyph as the commit action.
class GitSyncBadge {
  /// Uncommitted files.
  static const String changed = '↑';

  /// Commits made locally but not pushed yet.
  static const IconData ahead = Icons.cloud_upload;

  /// Commits on the remote that are not local yet.
  static const String behind = '↓';

  /// Commits on a branch that exists on NO remote yet — needs Publish, not Push.
  ///
  /// Deliberately a different glyph from [ahead]: `GitActionIcons.publish` is
  /// also `Icons.cloud_upload`, so reusing that here would make "needs push" and
  /// "never published" look identical. Same green, because both mean "you have
  /// local work that is not on the server".
  static const IconData unpublished = Icons.cloud_off;

  static const Color changedColor = Colors.orange;
  static const Color aheadColor = Colors.green;
  static const Color behindColor = Colors.cyan;
  static const Color unpublishedColor = Colors.green;
}

/// Colors used in log output
class AppLogColors {
  static const Color success = Colors.greenAccent;
  static const Color error = Colors.redAccent;
  static const Color warning = Colors.orangeAccent;
  static const Color terminalBg = Color(0xFF1E1E1E);
}

/// Colors for git status indicators in commit dialogs.
/// Values match xterm 256-color palette (consistent with [AnsiParser]).
class AppGitStatusColors {
  static const Color modified = Color(0xFFE5E510); // yellow — 'M'
  static const Color added = Color(0xFF0DBC79); // green — 'A'
  static const Color deleted = Color(0xFFCD3131); // red — 'D'
  static const Color renamed = Color(0xFF2472C8); // blue — 'R'

  /// Map git porcelain status code → color. `??` = untracked, fallback = unknown.
  static Color fromStatus(String status) {
    switch (status) {
      case 'M':
        return modified;
      case 'A':
        return added;
      case 'D':
        return deleted;
      case '??':
        return Colors.grey;
      case 'R':
        return renamed;
      default:
        return Colors.grey.shade300;
    }
  }
}

/// NavigationRail constants
class AppNav {
  static const double minExtendedWidth = 220;
}

/// Wrapper that makes any dialog draggable by its title bar area only.
///
/// Drag is restricted to the top [_dragHandleHeight] pixels of the dialog
/// (typical AlertDialog title area). Content below — TextField, log output,
/// SelectionArea — remains fully interactive: users can click and drag to
/// select text without accidentally moving the dialog.
class _DraggableDialog extends StatefulWidget {
  final Widget child;
  const _DraggableDialog({required this.child});

  @override
  State<_DraggableDialog> createState() => _DraggableDialogState();
}

class _DraggableDialogState extends State<_DraggableDialog> {
  final ValueNotifier<Offset> _offset = ValueNotifier(Offset.zero);

  // Height of the title bar drag zone, in logical pixels.
  // Covers default AlertDialog title padding (24px) + close button row (~40px) + bottom padding.
  static const double _dragHandleHeight = 80;
  bool _canDrag = false;

  @override
  void dispose() {
    _offset.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Transform wraps Listener so Listener.localPosition is relative to the
    // AlertDialog's rendered area — stays correct even after the dialog is
    // dragged away from its original centered position.
    return ValueListenableBuilder<Offset>(
      valueListenable: _offset,
      builder: (_, offset, child) => Transform.translate(
        offset: offset,
        child: child,
      ),
      child: Listener(
        behavior: HitTestBehavior.deferToChild,
        onPointerDown: (event) {
          _canDrag = event.localPosition.dy < _dragHandleHeight;
        },
        onPointerMove: (event) {
          if (!_canDrag) return;
          if (event.buttons != 0 || event.down) {
            _offset.value += event.delta;
          }
        },
        onPointerUp: (_) => _canDrag = false,
        onPointerCancel: (_) => _canDrag = false,
        child: widget.child,
      ),
    );
  }
}
