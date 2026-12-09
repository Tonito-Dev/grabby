import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:iconsax_plus/iconsax_plus.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../models/download_item.dart';
import '../theme/neu_theme.dart';
import 'common.dart' show FileThumb;

/// Toasts that drop in from the top, like iOS banners.
///
/// One at a time: a new toast replaces the current one. Swipe up to dismiss;
/// holding a finger on it keeps it open. A download toast follows its item
/// live (progress, speed, time left) and turns into "Downloaded" with an
/// Open button when the file is done.
class TopToast {
  TopToast._();

  static OverlayEntry? _entry;
  static GlobalKey<_ToastViewState>? _key;
  static String? _itemId;

  /// Whether the toast on screen is following [itemId].
  static bool isShowing(String itemId) => _entry != null && _itemId == itemId;

  static void _show(BuildContext context, _ToastSpec spec) {
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;
    _remove();
    final key = GlobalKey<_ToastViewState>();
    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (_) => _ToastView(
        key: key,
        spec: spec,
        onGone: () {
          if (identical(_entry, entry)) _remove();
        },
      ),
    );
    _entry = entry;
    _key = key;
    _itemId = spec.item?.id;
    overlay.insert(entry);
  }

  static void _remove() {
    _entry?.remove();
    _entry = null;
    _key = null;
    _itemId = null;
  }

  /// Slides the current toast away.
  static void dismiss() => _key?.currentState?._dismiss();
}

class _ToastSpec {
  const _ToastSpec({
    this.icon,
    this.iconColor,
    this.message,
    this.actionLabel,
    this.onAction,
    this.item,
    this.onOpen,
    this.onRetry,
    this.duration = const Duration(milliseconds: 3200),
  });

  final IconData? icon;
  final Color? iconColor;
  final String? message;
  final String? actionLabel;
  final VoidCallback? onAction;
  final DownloadItem? item;
  final VoidCallback? onOpen;
  final VoidCallback? onRetry;
  final Duration duration;
}

/// A short message, with an optional action button.
void showTopToast(
  BuildContext context,
  String message, {
  IconData? icon,
  Color? iconColor,
  String? actionLabel,
  VoidCallback? onAction,
}) {
  TopToast._show(
    context,
    _ToastSpec(
      icon: icon ?? IconsaxPlusBroken.info_circle,
      iconColor: iconColor,
      message: message,
      actionLabel: actionLabel,
      onAction: onAction,
      duration: Duration(milliseconds: actionLabel == null ? 2800 : 4500),
    ),
  );
}

/// A toast that follows [item]: live progress while it downloads, then
/// "Downloaded" with Open, or the error with Retry.
void showDownloadToast(
  BuildContext context,
  DownloadItem item, {
  required VoidCallback onOpen,
  required VoidCallback onRetry,
}) {
  TopToast._show(
    context,
    _ToastSpec(item: item, onOpen: onOpen, onRetry: onRetry, duration: const Duration(seconds: 6)),
  );
}

class _ToastView extends StatefulWidget {
  const _ToastView({super.key, required this.spec, required this.onGone});
  final _ToastSpec spec;
  final VoidCallback onGone;

  @override
  State<_ToastView> createState() => _ToastViewState();
}

class _ToastViewState extends State<_ToastView> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 520),
    reverseDuration: const Duration(milliseconds: 260),
  );
  Timer? _timer;
  double _drag = 0;
  bool _held = false;
  DownloadStatus? _lastStatus;

  DownloadItem? get _item => widget.spec.item;

  @override
  void initState() {
    super.initState();
    HapticFeedback.lightImpact();
    _c.forward();
    _lastStatus = _item?.status;
    _item?.addListener(_onItem);
    _arm(widget.spec.duration);
  }

  @override
  void dispose() {
    _timer?.cancel();
    _item?.removeListener(_onItem);
    _c.dispose();
    super.dispose();
  }

  void _arm(Duration d) {
    _timer?.cancel();
    _timer = Timer(d, () {
      if (!_held) _dismiss();
    });
  }

  void _onItem() {
    final s = _item!.status;
    if (s == _lastStatus) return;
    _lastStatus = s;
    // Finished while on screen: show the result a little longer.
    if (s.isFinished) {
      HapticFeedback.mediumImpact();
      _arm(const Duration(seconds: 4));
    }
  }

  Future<void> _dismiss() async {
    _timer?.cancel();
    if (!mounted) return;
    await _c.reverse();
    widget.onGone();
  }

  void _act(VoidCallback? f) {
    f?.call();
    _dismiss();
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final macBar = !kIsWeb && Platform.isMacOS ? 28.0 : 0.0;
    final top = mq.padding.top + macBar + 8;

    final card = _item == null
        ? _MessageCard(spec: widget.spec, onAction: () => _act(widget.spec.onAction))
        : ListenableBuilder(
            listenable: _item!,
            builder: (context, _) => _DownloadCard(
              item: _item!,
              onOpen: () => _act(widget.spec.onOpen),
              onRetry: () => _act(widget.spec.onRetry),
            ),
          );

    return Positioned(
      top: top,
      left: 12,
      right: 12,
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: AnimatedBuilder(
            animation: _c,
            builder: (context, child) {
              final t = _c.status == AnimationStatus.reverse
                  ? Curves.easeIn.transform(_c.value)
                  : Curves.easeOutBack.transform(_c.value);
              final dy = (1 - t) * -(top + 90) + (_drag < 0 ? _drag : _drag * 0.25);
              return Transform.translate(
                offset: Offset(0, dy),
                child: Opacity(opacity: _c.value.clamp(0.0, 1.0), child: child),
              );
            },
            child: GestureDetector(
              onPanDown: (_) => setState(() => _held = true),
              onPanCancel: () => setState(() => _held = false),
              onVerticalDragUpdate: (d) => setState(() => _drag += d.delta.dy),
              onVerticalDragEnd: (d) {
                _held = false;
                if (_drag < -24 || d.primaryVelocity! < -300) {
                  _dismiss();
                } else {
                  setState(() => _drag = 0);
                  _arm(const Duration(seconds: 2));
                }
              },
              onTapUp: (_) {
                _held = false;
                _arm(const Duration(seconds: 2));
              },
              child: Material(type: MaterialType.transparency, child: _Shell(child: card)),
            ),
          ),
        ),
      ),
    );
  }
}

/// The toast surface: a solid, softly lifted card.
class _Shell extends StatelessWidget {
  const _Shell({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final neu = context.neu;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
      decoration: BoxDecoration(
        color: neu.isDark ? const Color(0xFF2A2F38) : Color.lerp(neu.background, Colors.white, 0.75),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: neu.isDark ? Colors.white.withValues(alpha: 0.06) : Colors.white,
          width: 0.8,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: neu.isDark ? 0.45 : 0.10),
            blurRadius: 30,
            offset: const Offset(0, 12),
          ),
          BoxShadow(
            color: neu.shadowDark.withValues(alpha: neu.isDark ? 0.6 : 0.45),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: child,
    );
  }
}

class _MessageCard extends StatelessWidget {
  const _MessageCard({required this.spec, required this.onAction});
  final _ToastSpec spec;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    final neu = context.neu;
    final color = spec.iconColor ?? neu.accent;
    return Row(children: [
      Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(color: color.withValues(alpha: 0.14), shape: BoxShape.circle),
        alignment: Alignment.center,
        child: Icon(spec.icon, size: 19, color: color),
      ),
      const SizedBox(width: 12),
      Expanded(
        child: Text(
          spec.message ?? '',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, height: 1.3, color: neu.textPrimary),
        ),
      ),
      if (spec.actionLabel != null) ...[
        const SizedBox(width: 10),
        _ActionPill(label: spec.actionLabel!, onTap: onAction),
      ],
    ]);
  }
}

class _DownloadCard extends StatelessWidget {
  const _DownloadCard({required this.item, required this.onOpen, required this.onRetry});
  final DownloadItem item;
  final VoidCallback onOpen;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final neu = context.neu;
    final s = item.status;
    final done = s == DownloadStatus.completed;
    final failed = s == DownloadStatus.failed || s == DownloadStatus.canceled;
    final meta = TextStyle(
      fontSize: 12.5,
      color: neu.textTertiary,
      fontFeatures: const [FontFeature.tabularFigures()],
    );

    final (String status, Color statusColor) = switch (s) {
      DownloadStatus.queued => ('Waiting to start', neu.textTertiary),
      DownloadStatus.running => ('Downloading', neu.accent),
      DownloadStatus.paused => ('Paused', neu.warning),
      DownloadStatus.completed => ('Downloaded', neu.success),
      DownloadStatus.failed => ('Download failed', neu.danger),
      DownloadStatus.canceled => ('Canceled', neu.textTertiary),
    };

    String detail;
    if (done) {
      detail = [if (item.total > 0) formatBytes(item.total), 'Saved to ${item.kind.folder}'].join(' · ');
    } else if (failed) {
      detail = item.error ?? 'Tap Retry to try again';
    } else if (s == DownloadStatus.running && item.hasKnownSize) {
      detail = [
        '${(item.progress * 100).round()}%',
        if (item.speed > 0) formatSpeed(item.speed),
        if (formatEta(item.eta).isNotEmpty) formatEta(item.eta),
      ].join(' · ');
    } else {
      detail = item.hasKnownSize ? formatBytes(item.total) : 'Starting…';
    }

    return Row(children: [
      Stack(clipBehavior: Clip.none, children: [
        FileThumb(kind: item.kind, filename: item.filename, thumbnail: item.thumbnail, size: 42),
        if (done || failed)
          Positioned(
            right: -4,
            bottom: -4,
            child: Container(
              width: 18,
              height: 18,
              decoration: BoxDecoration(
                color: done ? neu.success : neu.danger,
                shape: BoxShape.circle,
                border: Border.all(color: neu.isDark ? const Color(0xFF2A2F38) : Colors.white, width: 2),
              ),
              child: Icon(done ? Icons.check_rounded : Icons.close_rounded, size: 11, color: Colors.white),
            ),
          ),
      ]),
      const SizedBox(width: 12),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Text(status,
              style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, letterSpacing: 0.2, color: statusColor)),
          const SizedBox(height: 2),
          Text(
            item.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, letterSpacing: -0.2, color: neu.textPrimary),
          ),
          if (s.isActive) ...[
            const SizedBox(height: 7),
            ClipRRect(
              borderRadius: BorderRadius.circular(2),
              child: SizedBox(
                height: 4,
                child: LinearProgressIndicator(
                  value: item.hasKnownSize && s != DownloadStatus.queued ? item.progress : null,
                  color: s == DownloadStatus.paused ? neu.warning : neu.accent,
                  backgroundColor: neu.shadowDark.withValues(alpha: neu.isDark ? 0.9 : 0.45),
                ),
              ),
            ),
          ],
          const SizedBox(height: 5),
          Text(detail,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: failed ? meta.copyWith(color: neu.danger) : meta),
        ]),
      ),
      if (done || failed) ...[
        const SizedBox(width: 10),
        _ActionPill(label: done ? 'Open' : 'Retry', onTap: done ? onOpen : onRetry),
      ],
    ]);
  }
}

class _ActionPill extends StatelessWidget {
  const _ActionPill({required this.label, required this.onTap});
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final neu = context.neu;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(color: neu.accent, borderRadius: BorderRadius.circular(18)),
        child: Text(label, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: neu.onAccent)),
      ),
    );
  }
}
