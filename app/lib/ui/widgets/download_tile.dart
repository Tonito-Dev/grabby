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
import '../viewer/open_download.dart';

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
    final small = theme.textTheme.bodySmall!;
    final showFilename = item.title != item.filename;

    return GestureDetector(
      onLongPress: () {
        HapticFeedback.mediumImpact();
        showItemActions(context, item, manager);
      },
      onSecondaryTap: () => showItemActions(context, item, manager),
      onTap: status == DownloadStatus.completed ? () => _open(context) : null,
      child: Neu(
        radius: 20,
        depth: 0.8,
        padding: const EdgeInsets.fromLTRB(14, 14, 10, 14),
        child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
          FileThumb(kind: item.kind, filename: item.filename, thumbnail: item.thumbnail, size: 50),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(
                item.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleSmall?.copyWith(fontSize: 14.5),
              ),
              const SizedBox(height: 4),
              // Where the file goes: folder path and, for videos, the filename.
              Row(children: [
                Icon(IconsaxPlusBroken.folder_2, size: 13, color: item.kind.color),
                const SizedBox(width: 5),
                Flexible(
                  child: Text.rich(
                    TextSpan(children: [
                      TextSpan(text: manager.folderLabel(item)),
                      if (showFilename)
                        TextSpan(text: '  ·  ${item.filename}', style: TextStyle(color: neu.textTertiary)),
                    ]),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: small.copyWith(color: neu.textSecondary, fontSize: 12),
                  ),
                ),
              ]),
              if (active) ...[
                const SizedBox(height: 10),
                NeuProgressBar(
                  value: item.progress,
                  height: 5,
                  indeterminate: status == DownloadStatus.running && !item.hasKnownSize,
                  color: status == DownloadStatus.paused ? neu.warning : null,
                ),
              ],
              const SizedBox(height: 7),
              _statusLine(context),
            ]),
          ),
          const SizedBox(width: 10),
          _PrimaryAction(item: item, manager: manager, onOpen: () => _open(context)),
          SizedBox(
            width: 34,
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

  Widget _statusLine(BuildContext context) {
    final neu = context.neu;
    final base = Theme.of(context).textTheme.labelMedium!.copyWith(
          fontSize: 12,
          fontFeatures: const [FontFeature.tabularFigures()],
        );
    final sizeText = item.hasKnownSize
        ? '${formatBytes(item.received)} of ${formatBytes(item.total)}'
        : formatBytes(item.received);

    String left;
    Color? leftColor;
    String right = '';
    Color? rightColor;
    switch (item.status) {
      case DownloadStatus.running:
        left = sizeText;
        right = [
          formatSpeed(item.speed),
          if (formatEta(item.eta).isNotEmpty) formatEta(item.eta),
        ].join('  ·  ');
        rightColor = neu.accent;
      case DownloadStatus.queued:
        left = 'Waiting in queue';
        right = item.hasKnownSize ? formatBytes(item.total) : '';
      case DownloadStatus.paused:
        left = 'Paused  ·  $sizeText';
        leftColor = neu.warning;
        right = item.hasKnownSize ? '${(item.progress * 100).toStringAsFixed(0)}%' : '';
      case DownloadStatus.completed:
        left = [
          if (item.total > 0) formatBytes(item.total),
          if (item.qualityLabel != null) item.qualityLabel!,
          if (item.completedAt != null) formatRelativeDate(item.completedAt!),
        ].join('  ·  ');
      case DownloadStatus.failed:
        left = item.error ?? 'Download failed';
        leftColor = neu.danger;
      case DownloadStatus.canceled:
        left = 'Canceled';
        leftColor = neu.textTertiary;
    }
    return Row(children: [
      Expanded(
        child: Text(left,
            maxLines: 1, overflow: TextOverflow.ellipsis, style: base.copyWith(color: leftColor)),
      ),
      if (right.isNotEmpty)
        Text(right, style: base.copyWith(color: rightColor, fontWeight: rightColor != null ? FontWeight.w600 : null)),
    ]);
  }

  Future<void> _open(BuildContext context) async {
    await openDownload(context, manager, item);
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
    leading: FileThumb(kind: item.kind, filename: item.filename, thumbnail: item.thumbnail, size: 46),
    actions: [
      if (s == DownloadStatus.completed) ...[
        SheetAction(IconsaxPlusBroken.export_3, 'Open', () => openDownload(context, manager, item)),
        if (Platforms.isMobile)
          SheetAction(IconsaxPlusBroken.export, 'Open with…', () => manager.openFile(item)),
        if (manager.canShare)
          SheetAction(IconsaxPlusBroken.share, 'Share file', () => manager.share(item)),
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
        showToast(context, 'Link copied', icon: IconsaxPlusBroken.tick_circle, iconColor: context.neu.success);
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
