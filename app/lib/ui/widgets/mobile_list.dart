import 'package:flutter/services.dart';
import 'package:iconsax_plus/iconsax_plus.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../models/download_item.dart';
import '../../models/file_kind.dart';
import '../../services/download_manager.dart';
import '../theme/neu_theme.dart';
import 'common.dart';
import 'download_tile.dart' show showItemActions;
import 'file_icons.dart';
import 'glass.dart';

/// Phone building blocks in the style of iOS grouped lists: one softly
/// raised card per group, rows divided by hairlines, nothing heavier.

/// A rounded card holding [children] separated by inset hairlines.
class InsetGroup extends StatelessWidget {
  const InsetGroup({super.key, required this.children, this.dividerIndent = 68});

  final List<Widget> children;

  /// Where the hairline starts, so it lines up with the row text.
  final double dividerIndent;

  @override
  Widget build(BuildContext context) {
    final neu = context.neu;
    return Glass.frosted(
      radius: 20,
      child: Column(children: [
        for (var i = 0; i < children.length; i++) ...[
          if (i > 0)
            Padding(
              padding: EdgeInsets.only(left: dividerIndent),
              child: Container(
                height: 0.6,
                color: neu.isDark ? Colors.white.withValues(alpha: 0.07) : neu.shadowDark.withValues(alpha: 0.5),
              ),
            ),
          children[i],
        ],
      ]),
    );
  }
}

/// Section caption plus its group, with consistent spacing.
class MobileSection extends StatelessWidget {
  const MobileSection({super.key, required this.label, required this.child, this.trailing});

  final String label;
  final Widget child;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 22),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SectionLabel(label, trailing: trailing),
          child,
        ]),
      );
}

/// One download in a phone list. Listens to its own item only.
class DownloadRow extends StatelessWidget {
  const DownloadRow({super.key, required this.item, required this.manager});

  final DownloadItem item;
  final DownloadManager manager;

  @override
  Widget build(BuildContext context) => Appear(
        child: RepaintBoundary(
          child: ListenableBuilder(
            listenable: item,
            builder: (context, _) => _DownloadRowBody(item: item, manager: manager),
          ),
        ),
      );
}

class _DownloadRowBody extends StatelessWidget {
  const _DownloadRowBody({required this.item, required this.manager});

  final DownloadItem item;
  final DownloadManager manager;

  @override
  Widget build(BuildContext context) {
    final neu = context.neu;
    final s = item.status;
    final active = s.isActive;
    final meta = TextStyle(
      fontSize: 12.5,
      height: 1.2,
      color: neu.textTertiary,
      fontFeatures: const [FontFeature.tabularFigures()],
    );

    String left;
    Color? leftColor;
    String right = '';
    switch (s) {
      case DownloadStatus.running:
        left = item.hasKnownSize
            ? '${formatBytes(item.received)} of ${formatBytes(item.total)}'
            : formatBytes(item.received);
        right = formatSpeed(item.speed);
      case DownloadStatus.queued:
        left = 'Waiting in queue';
      case DownloadStatus.paused:
        left = item.hasKnownSize
            ? 'Paused · ${formatBytes(item.received)} of ${formatBytes(item.total)}'
            : 'Paused';
        leftColor = neu.warning;
      case DownloadStatus.completed:
        left = [
          if (item.total > 0) formatBytes(item.total),
          item.kind.folder,
          if (item.completedAt != null) formatRelativeDate(item.completedAt!),
        ].join(' · ');
      case DownloadStatus.failed:
        left = item.error ?? 'Download failed';
        leftColor = neu.danger;
      case DownloadStatus.canceled:
        left = 'Canceled';
    }
    final eta = s == DownloadStatus.running ? formatEta(item.eta) : '';

    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: () {
          if (s == DownloadStatus.completed) {
            _open(context);
          } else {
            showItemActions(context, item, manager);
          }
        },
        onLongPress: () {
          HapticFeedback.mediumImpact();
          showItemActions(context, item, manager);
        },
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
          child: Row(children: [
            FileThumb(kind: item.kind, filename: item.filename, thumbnail: item.thumbnail, size: 42),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(
                  item.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.2,
                    color: neu.textPrimary,
                  ),
                ),
                const SizedBox(height: 5),
                if (active) ...[
                  _Bar(
                    value: item.hasKnownSize ? item.progress : null,
                    color: s == DownloadStatus.paused ? neu.warning : neu.accent,
                  ),
                  const SizedBox(height: 6),
                ],
                Row(children: [
                  Expanded(
                    child: Text(left,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: meta.copyWith(color: leftColor)),
                  ),
                  if (right.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    Text(right, style: meta.copyWith(color: neu.accent, fontWeight: FontWeight.w600)),
                  ],
                ]),
                if (eta.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(eta, style: meta),
                ],
              ]),
            ),
            const SizedBox(width: 8),
            _RowAction(item: item, manager: manager),
          ]),
        ),
      ),
    );
  }

  Future<void> _open(BuildContext context) async {
    if (!await manager.fileExists(item)) {
      if (context.mounted) showToast(context, 'The file was moved or deleted.', icon: IconsaxPlusBroken.warning_2, iconColor: context.neu.warning);
      return;
    }
    await manager.openFile(item);
  }
}

/// Thin flat progress bar; indeterminate when [value] is null.
class _Bar extends StatelessWidget {
  const _Bar({required this.value, required this.color});
  final double? value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final neu = context.neu;
    return ClipRRect(
      borderRadius: BorderRadius.circular(2),
      child: SizedBox(
        height: 4,
        child: LinearProgressIndicator(
          value: value,
          color: color,
          backgroundColor: neu.shadowDark.withValues(alpha: neu.isDark ? 0.9 : 0.45),
        ),
      ),
    );
  }
}

class _RowAction extends StatelessWidget {
  const _RowAction({required this.item, required this.manager});
  final DownloadItem item;
  final DownloadManager manager;

  @override
  Widget build(BuildContext context) {
    final neu = context.neu;
    final (IconData? icon, String tip, Color color, VoidCallback? onTap) = switch (item.status) {
      DownloadStatus.running || DownloadStatus.queued =>
        (Icons.pause_rounded, 'Pause', neu.textSecondary, () => manager.pause(item)),
      DownloadStatus.paused => (Icons.play_arrow_rounded, 'Resume', neu.accent, () => manager.resume(item)),
      DownloadStatus.failed || DownloadStatus.canceled =>
        (IconsaxPlusBroken.refresh, 'Retry', neu.danger, () => manager.retry(item)),
      DownloadStatus.completed => (null, '', neu.textTertiary, null),
    };
    if (icon == null) {
      return Icon(IconsaxPlusBroken.arrow_right_3, size: 16, color: neu.textTertiary.withValues(alpha: 0.7));
    }
    return Tooltip(
      message: tip,
      child: GestureDetector(
        onTap: () {
          HapticFeedback.selectionClick();
          onTap!();
        },
        child: Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(shape: BoxShape.circle, color: color.withValues(alpha: 0.12)),
          alignment: Alignment.center,
          child: Icon(icon, size: 20, color: color),
        ),
      ),
    );
  }
}

/// A category folder in a phone list (Library).
class FolderRow extends StatelessWidget {
  const FolderRow({super.key, required this.kind, required this.count, required this.bytes, required this.onTap});

  final FileKind kind;
  final int count;
  final int bytes;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final neu = context.neu;
    final empty = count == 0;
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 11, 12, 11),
          child: Row(children: [
            Opacity(opacity: empty ? 0.5 : 1, child: FolderIcon(color: kind.color, glyph: kind.icon, size: 38)),
            const SizedBox(width: 14),
            Expanded(
              child: Text(kind.folder,
                  style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w500, color: neu.textPrimary)),
            ),
            Text(
              empty ? 'Empty' : '$count  ·  ${formatBytes(bytes)}',
              style: TextStyle(fontSize: 13, color: neu.textTertiary),
            ),
            const SizedBox(width: 6),
            Icon(IconsaxPlusBroken.arrow_right_3, size: 16, color: neu.textTertiary.withValues(alpha: 0.7)),
          ]),
        ),
      ),
    );
  }
}

/// Compact "new download" control for phone headers.
class AddButton extends StatelessWidget {
  const AddButton({super.key, required this.onPressed});
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final neu = context.neu;
    return Tooltip(
      message: 'New download',
      child: GestureDetector(
        onTap: () {
          HapticFeedback.lightImpact();
          onPressed();
        },
        child: Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: neu.accent,
            boxShadow: [
              BoxShadow(color: neu.accent.withValues(alpha: 0.28), blurRadius: 10, offset: const Offset(0, 3)),
            ],
          ),
          alignment: Alignment.center,
          child: Icon(IconsaxPlusBroken.add, size: 24, color: neu.onAccent),
        ),
      ),
    );
  }
}

/// Fades and lifts its child in once, when it first appears.
class Appear extends StatelessWidget {
  const Appear({super.key, required this.child, this.delay = Duration.zero});
  final Widget child;
  final Duration delay;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: const Duration(milliseconds: 360) + delay,
        curve: Interval(delay.inMilliseconds / (360 + delay.inMilliseconds), 1, curve: Curves.easeOutCubic),
        builder: (context, t, child) => Opacity(
          opacity: t,
          child: Transform.translate(offset: Offset(0, (1 - t) * 12), child: child),
        ),
        child: child,
      );
}
