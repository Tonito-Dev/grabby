import 'package:flutter/services.dart';
import 'package:iconsax_plus/iconsax_plus.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../models/download_item.dart';
import '../../services/download_manager.dart';
import '../theme/neu_theme.dart';
import 'common.dart';
import 'download_tile.dart' show showItemActions;
import 'file_icons.dart';
import 'neu.dart';

/// Desktop list in the spirit of Internet Download Manager: one row per
/// download with File name, Size, Status, Time left, Transfer rate and
/// Last try columns. Double-click opens, right-click shows actions.
class DownloadTable extends StatelessWidget {
  const DownloadTable({super.key, required this.items, required this.manager});

  final List<DownloadItem> items;
  final DownloadManager manager;

  static const _flex = [46, 11, 18, 10, 11, 12];

  @override
  Widget build(BuildContext context) {
    final neu = context.neu;
    final head = Theme.of(context).textTheme.labelSmall!;
    Widget h(String t, int i, {TextAlign align = TextAlign.left}) =>
        Expanded(flex: _flex[i], child: Text(t.toUpperCase(), style: head, textAlign: align));
    return Neu(
      radius: 22,
      depth: 0.8,
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 10),
          child: Row(children: [
            h('File name', 0),
            h('Size', 1),
            h('Status', 2),
            h('Time left', 3),
            h('Speed', 4),
            h('Last try', 5),
            const SizedBox(width: 76),
          ]),
        ),
        Divider(height: 1, color: neu.shadowDark.withValues(alpha: 0.5)),
        for (var i = 0; i < items.length; i++) ...[
          if (i > 0) Divider(height: 1, indent: 20, endIndent: 20, color: neu.shadowDark.withValues(alpha: 0.35)),
          _Row(key: ValueKey(items[i].id), item: items[i], manager: manager),
        ],
      ]),
    );
  }
}

class _Row extends StatefulWidget {
  const _Row({super.key, required this.item, required this.manager});

  final DownloadItem item;
  final DownloadManager manager;

  @override
  State<_Row> createState() => _RowState();
}

class _RowState extends State<_Row> {
  bool _hover = false;

  DownloadItem get item => widget.item;

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: MouseRegion(
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onDoubleTap: _open,
          onSecondaryTap: () => showItemActions(context, item, widget.manager),
          onLongPress: () {
            HapticFeedback.mediumImpact();
            showItemActions(context, item, widget.manager);
          },
          child: ListenableBuilder(listenable: item, builder: (context, _) => _content(context)),
        ),
      ),
    );
  }

  Widget _content(BuildContext context) {
    final neu = context.neu;
    final theme = Theme.of(context);
    final cell = theme.textTheme.bodySmall!.copyWith(
      fontSize: 12.5,
      color: neu.textSecondary,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    const f = DownloadTable._flex;
    final s = item.status;

    final (statusText, statusColor) = switch (s) {
      DownloadStatus.running => (
          item.hasKnownSize ? '${(item.progress * 100).toStringAsFixed(1)}%' : 'Receiving',
          neu.accent
        ),
      DownloadStatus.queued => ('Queued', neu.textTertiary),
      DownloadStatus.paused => (
          item.hasKnownSize ? 'Paused · ${(item.progress * 100).toStringAsFixed(0)}%' : 'Paused',
          neu.warning
        ),
      DownloadStatus.completed => ('Complete', neu.success),
      DownloadStatus.failed => ('Error', neu.danger),
      DownloadStatus.canceled => ('Canceled', neu.textTertiary),
    };

    return AnimatedContainer(
      duration: const Duration(milliseconds: 120),
      color: _hover ? neu.accent.withValues(alpha: neu.isDark ? 0.06 : 0.04) : Colors.transparent,
      padding: const EdgeInsets.fromLTRB(20, 11, 12, 11),
      child: Row(children: [
        Expanded(
          flex: f[0],
          child: Row(children: [
            FileTypeIcon(filename: item.filename, size: 36),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(item.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(fontSize: 13.5, fontWeight: FontWeight.w500)),
                const SizedBox(height: 2),
                Row(children: [
                  Icon(IconsaxPlusBroken.folder_2, size: 12, color: item.kind.color),
                  const SizedBox(width: 4),
                  Flexible(
                    child: Text(
                      item.title == item.filename
                          ? widget.manager.folderLabel(item)
                          : '${widget.manager.folderLabel(item)}  ·  ${item.filename}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: cell.copyWith(fontSize: 11.5, color: neu.textTertiary),
                    ),
                  ),
                ]),
              ]),
            ),
          ]),
        ),
        Expanded(flex: f[1], child: Text(item.total > 0 ? formatBytes(item.total) : '—', style: cell)),
        Expanded(
          flex: f[2],
          child: Padding(
            padding: const EdgeInsets.only(right: 18),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(statusText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: cell.copyWith(color: statusColor, fontWeight: FontWeight.w600)),
              if (s.isActive) ...[
                const SizedBox(height: 5),
                NeuProgressBar(
                  value: item.progress,
                  height: 4,
                  indeterminate: s == DownloadStatus.running && !item.hasKnownSize,
                  color: s == DownloadStatus.paused ? neu.warning : null,
                ),
              ],
              if (s == DownloadStatus.failed && item.error != null)
                Tooltip(
                  message: item.error!,
                  child: Text(item.error!,
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: cell.copyWith(fontSize: 11)),
                ),
            ]),
          ),
        ),
        Expanded(
          flex: f[3],
          child: Text(s == DownloadStatus.running ? _eta(item.eta) : '', style: cell),
        ),
        Expanded(
          flex: f[4],
          child: Text(s == DownloadStatus.running ? formatSpeed(item.speed) : '', style: cell),
        ),
        Expanded(
          flex: f[5],
          child: Text(formatRelativeDate(item.completedAt ?? item.createdAt), style: cell),
        ),
        SizedBox(
          width: 76,
          child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
            _action(neu),
            const SizedBox(width: 4),
            IconButton(
              tooltip: 'More',
              visualDensity: VisualDensity.compact,
              icon: Icon(IconsaxPlusBroken.more, size: 18, color: neu.textTertiary),
              onPressed: () => showItemActions(context, item, widget.manager),
            ),
          ]),
        ),
      ]),
    );
  }

  String _eta(Duration? d) {
    if (d == null || d.inSeconds <= 0) return '—';
    return formatEta(d).replaceAll(' left', '');
  }

  Widget _action(NeuTheme neu) {
    final m = widget.manager;
    final (icon, tip, color, onTap) = switch (item.status) {
      DownloadStatus.running || DownloadStatus.queued =>
        (IconsaxPlusBroken.pause, 'Pause', neu.textSecondary, () => m.pause(item)),
      DownloadStatus.paused => (IconsaxPlusBroken.play, 'Resume', neu.accent, () => m.resume(item)),
      DownloadStatus.completed => (IconsaxPlusBroken.export_3, 'Open', neu.success, _open),
      _ => (IconsaxPlusBroken.refresh, 'Retry', neu.danger, () => m.retry(item)),
    };
    return NeuIconButton(icon: icon, tooltip: tip, color: color, size: 32, iconSize: 16, onPressed: onTap);
  }

  Future<void> _open() async {
    if (item.status != DownloadStatus.completed) return;
    if (!await widget.manager.fileExists(item)) {
      if (mounted) showToast(context, 'The file was moved or deleted.', icon: IconsaxPlusBroken.warning_2, iconColor: context.neu.warning);
      return;
    }
    await widget.manager.openFile(item);
  }
}
