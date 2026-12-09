import 'package:flutter/services.dart';
import 'package:iconsax_plus/iconsax_plus.dart';
import 'package:material_ui/material_ui.dart';

import '../../models/download_item.dart';
import '../../models/file_kind.dart';
import '../theme/neu_theme.dart';
import 'neu.dart';

/// Apple-style large title with an optional subtitle and trailing actions.
class LargeTitle extends StatelessWidget {
  const LargeTitle({super.key, required this.title, this.subtitle, this.trailing = const []});

  final String title;
  final Widget? subtitle;
  final List<Widget> trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: theme.textTheme.displaySmall, maxLines: 1, overflow: TextOverflow.ellipsis),
          if (subtitle != null) ...[
            const SizedBox(height: 4),
            DefaultTextStyle.merge(style: theme.textTheme.bodyMedium!, child: subtitle!),
          ],
        ]),
      ),
      for (final w in trailing) ...[const SizedBox(width: 12), w],
    ]);
  }
}

/// Uppercase caption above a group, like iOS Settings.
class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key, this.trailing});

  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(6, 6, 6, 10),
        child: Row(children: [
          Expanded(
            child: Text(text.toUpperCase(), style: Theme.of(context).textTheme.labelSmall),
          ),
          ?trailing,
        ]),
      );
}

/// Friendly placeholder for empty lists.
class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.action,
  });

  final IconData icon;
  final String title;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final neu = context.neu;
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Neu(
              circle: true,
              width: 132,
              height: 132,
              depth: 1.3,
              child: Center(
                child: Neu(
                  inset: true,
                  circle: true,
                  width: 92,
                  height: 92,
                  child: Center(
                    child: ShaderMask(
                      shaderCallback: (r) => neu.accentGradient.createShader(r),
                      child: Icon(icon, size: 40, color: Colors.white),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 28),
            Text(title, style: theme.textTheme.titleLarge, textAlign: TextAlign.center),
            const SizedBox(height: 8),
            Text(message, style: theme.textTheme.bodyMedium, textAlign: TextAlign.center),
            if (action != null) ...[const SizedBox(height: 24), action!],
          ]),
        ),
      ),
    );
  }
}

/// Coloured status capsule.
class StatusPill extends StatelessWidget {
  const StatusPill({super.key, required this.status});

  final DownloadStatus status;

  @override
  Widget build(BuildContext context) {
    final neu = context.neu;
    final (label, color) = switch (status) {
      DownloadStatus.queued => ('Queued', neu.textTertiary),
      DownloadStatus.running => ('Downloading', neu.accent),
      DownloadStatus.paused => ('Paused', neu.warning),
      DownloadStatus.completed => ('Done', neu.success),
      DownloadStatus.failed => ('Failed', neu.danger),
      DownloadStatus.canceled => ('Canceled', neu.textTertiary),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.13),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label,
        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: color, letterSpacing: 0.1),
      ),
    );
  }
}

/// Thumbnail for a download: the video poster if there is one, otherwise
/// the file-type icon. Images are decoded at display size to save memory.
class FileThumb extends StatelessWidget {
  const FileThumb({super.key, required this.kind, this.thumbnail, this.size = 56});

  final FileKind kind;
  final String? thumbnail;
  final double size;

  @override
  Widget build(BuildContext context) {
    final fallback = IconBadge(icon: kind.icon, color: kind.color, size: size, radius: 16);
    if (thumbnail == null) return fallback;
    final px = (size * MediaQuery.devicePixelRatioOf(context)).round();
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: SizedBox(
        width: size,
        height: size,
        child: Stack(fit: StackFit.expand, children: [
          Image.network(
            thumbnail!,
            fit: BoxFit.cover,
            cacheWidth: (px * 16 / 9).round(),
            filterQuality: FilterQuality.medium,
            gaplessPlayback: true,
            errorBuilder: (_, _, _) => fallback,
            frameBuilder: (context, child, frame, sync) => AnimatedOpacity(
              opacity: frame == null && !sync ? 0 : 1,
              duration: const Duration(milliseconds: 250),
              child: child,
            ),
          ),
          Positioned(
            right: 4,
            bottom: 4,
            child: Container(
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.55),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Icon(
                kind == FileKind.audio ? IconsaxPlusBroken.music : IconsaxPlusBroken.play,
                size: 10,
                color: Colors.white,
              ),
            ),
          ),
        ]),
      ),
    );
  }
}

/// One row in an action sheet.
class SheetAction {
  const SheetAction(this.icon, this.label, this.onTap, {this.destructive = false});
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool destructive;
}

/// Shows an iOS-style action sheet as a neumorphic bottom sheet.
Future<void> showActionSheet(
  BuildContext context, {
  required String title,
  String? subtitle,
  Widget? leading,
  required List<SheetAction> actions,
}) {
  return showModalBottomSheet<void>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    constraints: const BoxConstraints(maxWidth: 520),
    builder: (context) {
      final neu = context.neu;
      final theme = Theme.of(context);
      return Padding(
        padding: const EdgeInsets.fromLTRB(20, 10, 20, 20),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const SheetGrabber(),
          const SizedBox(height: 16),
          Row(children: [
            if (leading != null) ...[leading, const SizedBox(width: 14)],
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: theme.textTheme.titleMedium, maxLines: 2, overflow: TextOverflow.ellipsis),
                if (subtitle != null) ...[
                  const SizedBox(height: 3),
                  Text(subtitle, style: theme.textTheme.bodySmall, maxLines: 1, overflow: TextOverflow.ellipsis),
                ],
              ]),
            ),
          ]),
          const SizedBox(height: 18),
          Neu(
            radius: 22,
            depth: 0.8,
            child: Column(children: [
              for (var i = 0; i < actions.length; i++) ...[
                if (i > 0) Divider(height: 1, indent: 56, color: neu.shadowDark.withValues(alpha: 0.4)),
                _SheetRow(action: actions[i]),
              ],
            ]),
          ),
        ]),
      );
    },
  );
}

class _SheetRow extends StatelessWidget {
  const _SheetRow({required this.action});
  final SheetAction action;

  @override
  Widget build(BuildContext context) {
    final neu = context.neu;
    final color = action.destructive ? neu.danger : neu.textPrimary;
    return InkWell(
      borderRadius: BorderRadius.circular(22),
      onTap: () {
        HapticFeedback.selectionClick();
        Navigator.of(context).pop();
        action.onTap();
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 15),
        child: Row(children: [
          Icon(action.icon, size: 22, color: action.destructive ? neu.danger : neu.accent),
          const SizedBox(width: 16),
          Expanded(
            child: Text(action.label,
                style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w500, color: color, letterSpacing: -0.2)),
          ),
        ]),
      ),
    );
  }
}

/// The small handle at the top of a bottom sheet.
class SheetGrabber extends StatelessWidget {
  const SheetGrabber({super.key});

  @override
  Widget build(BuildContext context) => Container(
        width: 40,
        height: 5,
        decoration: BoxDecoration(
          color: context.neu.textTertiary.withValues(alpha: 0.45),
          borderRadius: BorderRadius.circular(3),
        ),
      );
}

/// Confirmation dialog in the app's style. Returns true when confirmed.
Future<bool> confirm(
  BuildContext context, {
  required String title,
  required String message,
  String confirmLabel = 'Delete',
  bool destructive = true,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (context) {
      final neu = context.neu;
      return AlertDialog(
        title: Text(title),
        content: Text(message),
        actionsPadding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        actions: [
          Row(children: [
            Expanded(
              child: NeuButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Cancel'),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: NeuButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text(confirmLabel,
                    style: TextStyle(color: destructive ? neu.danger : neu.accent)),
              ),
            ),
          ]),
        ],
      );
    },
  );
  return result ?? false;
}

void showToast(BuildContext context, String message, {String? actionLabel, VoidCallback? onAction}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  final width = MediaQuery.sizeOf(context).width;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: Text(message),
      width: width >= 760 ? 440 : null,
      duration: const Duration(seconds: 3),
      action: actionLabel == null ? null : SnackBarAction(label: actionLabel, onPressed: onAction ?? () {}),
    ));
}
