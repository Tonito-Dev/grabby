import 'package:flutter/services.dart';
import 'package:iconsax_plus/iconsax_plus.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/platform.dart';
import '../../models/download_item.dart';
import '../../services/download_manager.dart';
import '../theme/neu_theme.dart';
import 'common.dart';
import 'neu.dart';

/// A download card. It listens to its own [DownloadItem] only, so progress
/// ticks repaint this card and nothing else.
class DownloadTile extends StatelessWidget {
  const DownloadTile({super.key, required this.item, required this.manager});

  final DownloadItem item;
  final DownloadManager manager;

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: ListenableBuilder(
        listenable: item,
        builder: (context, _) => _TileBody(item: item, manager: manager),
      ),
    );
  }
}

class _TileBody extends StatelessWidget {
  const _TileBody({required this.item, required this.manager});

  final DownloadItem item;
  final DownloadManager manager;

  @override
  Widget build(BuildContext context) {
    final neu = context.neu;
    final theme = Theme.of(context);
    final status = item.status;
    final active = status.isActive;

    return GestureDetector(
      onLongPress: () {
        HapticFeedback.mediumImpact();
        showItemActions(context, item, manager);
      },
      onSecondaryTap: () => showItemActions(context, item, manager),
      onTap: status == DownloadStatus.completed ? () => _open(context) : null,
      child: Neu(
        radius: 24,
        depth: 0.9,
        padding: const EdgeInsets.fromLTRB(14, 14, 12, 14),
        child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
          FileThumb(kind: item.kind, thumbnail: item.thumbnail),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(
                item.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleSmall,
              ),
              const SizedBox(height: 5),
              Row(children: [
                StatusPill(status: status),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _subtitle(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: status == DownloadStatus.failed ? neu.danger : null,
                    ),
                  ),
                ),
              ]),
              if (active) ...[
                const SizedBox(height: 11),
                NeuProgressBar(
                  value: item.progress,
                  height: 7,
                  indeterminate: status == DownloadStatus.running && !item.hasKnownSize,
                  color: status == DownloadStatus.paused ? neu.warning : null,
                ),
                const SizedBox(height: 7),
                Row(children: [
                  Expanded(
                    child: Text(
                      item.hasKnownSize
                          ? '${formatBytes(item.received)} of ${formatBytes(item.total)}'
                          : formatBytes(item.received),
                      style: theme.textTheme.labelMedium?.copyWith(fontSize: 12),
                    ),
                  ),
                  if (status == DownloadStatus.running)
                    Text(
                      [
                        formatSpeed(item.speed),
                        if (formatEta(item.eta).isNotEmpty) formatEta(item.eta),
                      ].join('  ·  '),
                      style: theme.textTheme.labelMedium?.copyWith(
                        fontSize: 12,
                        color: neu.accent,
                        fontWeight: FontWeight.w600,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    )
                  else if (item.hasKnownSize)
                    Text(
                      '${(item.progress * 100).toStringAsFixed(0)}%',
                      style: theme.textTheme.labelMedium?.copyWith(fontSize: 12),
                    ),
                ]),
              ],
            ]),
          ),
          const SizedBox(width: 10),
          _PrimaryAction(item: item, manager: manager, onOpen: () => _open(context)),
          const SizedBox(width: 6),
          SizedBox(
            width: 30,
            child: IconButton(
              padding: EdgeInsets.zero,
              tooltip: 'More',
              icon: Icon(IconsaxPlusBroken.more, size: 20, color: neu.textTertiary),
              onPressed: () => showItemActions(context, item, manager),
            ),
          ),
        ]),
      ),
    );
  }

  String _subtitle() {
    switch (item.status) {
      case DownloadStatus.completed:
        return [
          if (item.total > 0) formatBytes(item.total),
          item.qualityLabel ?? item.kind.label,
          if (item.completedAt != null) formatRelativeDate(item.completedAt!),
        ].join(' · ');
      case DownloadStatus.failed:
        return item.error ?? 'Something went wrong';
      case DownloadStatus.canceled:
        return 'Canceled ${formatRelativeDate(item.completedAt ?? item.createdAt)}';
      default:
        return item.qualityLabel ?? item.kind.label;
    }
  }

  Future<void> _open(BuildContext context) async {
    if (!await manager.fileExists(item)) {
      if (context.mounted) showToast(context, 'The file was moved or deleted.');
      return;
    }
    await manager.openFile(item);
  }
}

class _PrimaryAction extends StatelessWidget {
  const _PrimaryAction({required this.item, required this.manager, required this.onOpen});

  final DownloadItem item;
  final DownloadManager manager;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final neu = context.neu;
    return switch (item.status) {
      DownloadStatus.running || DownloadStatus.queued => NeuIconButton(
          icon: IconsaxPlusBroken.pause,
          tooltip: 'Pause',
          color: neu.accent,
          onPressed: () => manager.pause(item),
        ),
      DownloadStatus.paused => NeuIconButton(
          icon: IconsaxPlusBroken.play,
          tooltip: 'Resume',
          accent: true,
          onPressed: () => manager.resume(item),
        ),
      DownloadStatus.completed => NeuIconButton(
          icon: item.kind.name == 'video' || item.kind.name == 'audio'
              ? IconsaxPlusBroken.play_circle
              : IconsaxPlusBroken.export_3,
          tooltip: 'Open',
          color: neu.success,
          onPressed: onOpen,
        ),
      DownloadStatus.failed || DownloadStatus.canceled => NeuIconButton(
          icon: IconsaxPlusBroken.refresh,
          tooltip: 'Retry',
          color: neu.danger,
          onPressed: () => manager.retry(item),
        ),
    };
  }
}

/// Context actions for a download (long-press, right-click or "more").
void showItemActions(BuildContext context, DownloadItem item, DownloadManager manager) {
  final s = item.status;
  showActionSheet(
    context,
    title: item.title,
    subtitle: item.filename,
    leading: FileThumb(kind: item.kind, thumbnail: item.thumbnail, size: 46),
    actions: [
      if (s == DownloadStatus.completed) ...[
        SheetAction(IconsaxPlusBroken.export_3, 'Open', () => manager.openFile(item)),
        if (Platforms.isDesktop)
          SheetAction(IconsaxPlusBroken.folder_open, 'Show in folder', () => manager.showInFolder(item)),
      ],
      if (s == DownloadStatus.running || s == DownloadStatus.queued)
        SheetAction(IconsaxPlusBroken.pause, 'Pause', () => manager.pause(item)),
      if (s == DownloadStatus.paused)
        SheetAction(IconsaxPlusBroken.play, 'Resume', () => manager.resume(item)),
      if (s == DownloadStatus.failed || s == DownloadStatus.canceled || s == DownloadStatus.completed)
        SheetAction(IconsaxPlusBroken.refresh, 'Download again', () => manager.retry(item)),
      SheetAction(IconsaxPlusBroken.copy, 'Copy link', () {
        Clipboard.setData(ClipboardData(text: item.sourceUrl));
        showToast(context, 'Link copied');
      }),
      if (s.isActive)
        SheetAction(IconsaxPlusBroken.close_circle, 'Cancel download', () => manager.cancel(item),
            destructive: true),
      SheetAction(IconsaxPlusBroken.minus_cirlce, 'Remove from list', () => manager.remove(item),
          destructive: true),
      if (s == DownloadStatus.completed)
        SheetAction(IconsaxPlusBroken.trash, 'Delete file', () async {
          final ok = await confirm(
            context,
            title: 'Delete file?',
            message: '"${item.filename}" will be removed from your device.',
          );
          if (ok) await manager.remove(item, deleteFile: true);
        }, destructive: true),
    ],
  );
}
