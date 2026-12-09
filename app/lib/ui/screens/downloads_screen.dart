import 'dart:math' as math;

import 'package:iconsax_plus/iconsax_plus.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../models/download_item.dart';
import '../../models/file_kind.dart';
import '../../services/download_manager.dart';
import '../theme/neu_theme.dart';
import '../widgets/common.dart';
import '../widgets/download_table.dart';
import '../widgets/download_tile.dart';
import '../widgets/neu.dart';
import 'add_download_sheet.dart';

enum _Filter { all, active, done, failed }

class DownloadsScreen extends StatefulWidget {
  const DownloadsScreen({
    super.key,
    required this.manager,
    required this.compact,
    this.category,
    required this.onCategory,
  });

  final DownloadManager manager;

  /// Only show this category (Video, Music, Compressed…), or all when null.
  final FileKind? category;
  final ValueChanged<FileKind?> onCategory;

  /// Phone layout: leaves room for the floating tab bar.
  final bool compact;

  @override
  State<DownloadsScreen> createState() => _DownloadsScreenState();
}

class _DownloadsScreenState extends State<DownloadsScreen> {
  _Filter _filter = _Filter.all;

  DownloadManager get m => widget.manager;

  List<DownloadItem> _visible() {
    final Iterable<DownloadItem> base = switch (_filter) {
      _Filter.all => m.items,
      _Filter.active => m.active,
      _Filter.done => m.completed,
      _Filter.failed => m.failed,
    };
    final c = widget.category;
    return (c == null ? base : base.where((i) => i.kind == c)).toList();
  }

  @override
  Widget build(BuildContext context) {
    final pad = widget.compact ? 20.0 : 36.0;
    return ListenableBuilder(
      listenable: m,
      builder: (context, _) {
        final items = _visible();
        final hasPaused = m.items.any((i) => i.status == DownloadStatus.paused);
        final hasRunning = m.active.any((i) => i.status != DownloadStatus.paused);
        return CustomScrollView(
          physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
          slivers: [
            SliverPadding(
              padding: EdgeInsets.fromLTRB(pad, widget.compact ? 16 : 36, pad, 0),
              sliver: SliverToBoxAdapter(
                child: LargeTitle(
                  title: widget.category?.folder ?? 'Downloads',
                  subtitle: ValueListenableBuilder<TransferStats>(
                    valueListenable: m.stats,
                    builder: (context, s, _) => Text(
                      s.active == 0
                          ? 'No active downloads'
                          : s.allPaused
                              ? '${s.active} paused'
                              : '${s.active - s.paused} downloading${s.speed > 0 ? '  ·  ${formatSpeed(s.speed)}' : ''}',
                    ),
                  ),
                  trailing: [
                    if (hasRunning)
                      NeuIconButton(
                        icon: IconsaxPlusBroken.pause_circle,
                        tooltip: 'Pause all',
                        onPressed: m.pauseAll,
                      )
                    else if (hasPaused)
                      NeuIconButton(
                        icon: IconsaxPlusBroken.play_circle,
                        tooltip: 'Resume all',
                        onPressed: m.resumeAll,
                      ),
                    if (!widget.compact)
                      NeuButton(
                        accent: true,
                        onPressed: () => showAddDownload(context, m),
                        child: const Row(mainAxisSize: MainAxisSize.min, children: [
                          Icon(IconsaxPlusBroken.add, size: 20),
                          SizedBox(width: 8),
                          Text('New download'),
                        ]),
                      ),
                  ],
                ),
              ),
            ),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(pad, 24, pad, 0),
              sliver: SliverToBoxAdapter(child: _SpeedCard(manager: m)),
            ),
            if (widget.compact && m.items.isNotEmpty)
              SliverToBoxAdapter(
                child: SizedBox(
                  height: 64,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    physics: const BouncingScrollPhysics(),
                    padding: EdgeInsets.fromLTRB(pad, 18, pad, 6),
                    children: [
                      _CategoryChip(
                        label: 'All',
                        icon: IconsaxPlusBroken.category,
                        color: context.neu.accent,
                        selected: widget.category == null,
                        onTap: () => widget.onCategory(null),
                      ),
                      for (final k in FileKind.values)
                        if (m.items.any((i) => i.kind == k))
                          _CategoryChip(
                            label: k.folder,
                            icon: k.icon,
                            color: k.color,
                            selected: widget.category == k,
                            onTap: () => widget.onCategory(widget.category == k ? null : k),
                          ),
                    ],
                  ),
                ),
              ),
            if (m.items.isNotEmpty)
              SliverPadding(
                padding: EdgeInsets.fromLTRB(pad, widget.compact ? 12 : 22, pad, 6),
                sliver: SliverToBoxAdapter(
                  child: NeuSegmented<_Filter>(
                    value: _filter,
                    onChanged: (f) => setState(() => _filter = f),
                    segments: {
                      _Filter.all: 'All',
                      _Filter.active: 'Unfinished${_count(m.active)}',
                      _Filter.done: 'Finished',
                      _Filter.failed: 'Failed${_count(m.failed)}',
                    },
                  ),
                ),
              ),
            if (items.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: _empty(context),
              )
            else if (!widget.compact)
              SliverPadding(
                padding: EdgeInsets.fromLTRB(pad, 16, pad, 40),
                sliver: SliverToBoxAdapter(child: DownloadTable(items: items, manager: m)),
              )
            else
              SliverPadding(
                padding: EdgeInsets.fromLTRB(pad, 16, pad, 130),
                sliver: SliverList.separated(
                  itemCount: items.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 16),
                  itemBuilder: (context, i) => DownloadTile(
                    key: ValueKey(items[i].id),
                    item: items[i],
                    manager: m,
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  String _count(Iterable<DownloadItem> it) {
    final n = it.length;
    return n == 0 ? '' : ' $n';
  }

  Widget _empty(BuildContext context) {
    final (icon, title, message) = switch (_filter) {
      _Filter.all => (
          IconsaxPlusBroken.import_1,
          widget.category == null ? 'No downloads' : 'Nothing in ${widget.category!.folder}',
          'Copy a link and choose Paste Link, or share a link to grabby from another app.',
        ),
      _Filter.active => (IconsaxPlusBroken.import_1, 'No unfinished downloads', 'Downloads in progress appear here.'),
      _Filter.done => (IconsaxPlusBroken.tick_circle, 'No finished downloads', 'Completed files appear here.'),
      _Filter.failed => (IconsaxPlusBroken.tick_circle, 'No failed downloads', 'Downloads that stop with an error appear here.'),
    };
    return Padding(
      padding: EdgeInsets.only(bottom: widget.compact ? 110 : 0),
      child: EmptyState(
        icon: icon,
        title: title,
        message: message,
        action: _filter == _Filter.all
            ? NeuButton(
                accent: true,
                onPressed: () => showAddDownload(context, m),
                child: const Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(IconsaxPlusBroken.clipboard_text, size: 19),
                  SizedBox(width: 10),
                  Text('Paste Link'),
                ]),
              )
            : null,
      ),
    );
  }
}

/// Hero card with total speed and overall progress. Hidden when idle.
class _SpeedCard extends StatelessWidget {
  const _SpeedCard({required this.manager});

  final DownloadManager manager;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<TransferStats>(
      valueListenable: manager.stats,
      builder: (context, s, _) {
        return AnimatedSize(
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: s.active == 0 ? const SizedBox(width: double.infinity) : _content(context, s),
        );
      },
    );
  }

  Widget _content(BuildContext context, TransferStats s) {
    final neu = context.neu;
    final theme = Theme.of(context);
    return Neu(
      radius: 28,
      depth: 1.1,
      padding: const EdgeInsets.all(20),
      child: Row(children: [
        SizedBox(
          width: 84,
          height: 84,
          child: Neu(
            circle: true,
            inset: true,
            depth: 0.9,
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: TweenAnimationBuilder<double>(
                tween: Tween(end: s.progress),
                duration: const Duration(milliseconds: 600),
                curve: Curves.easeOutCubic,
                builder: (context, v, _) => CustomPaint(
                  painter: _RingPainter(
                    value: v,
                    gradient: LinearGradient(colors: [
                      s.allPaused ? neu.warning : neu.accent,
                      s.allPaused ? neu.warning : neu.accent,
                    ]),
                    track: neu.shadowDark,
                  ),
                  child: Center(
                    child: Text(
                      s.total > 0 ? '${(v * 100).round()}%' : '…',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 20),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('TRANSFER RATE', style: theme.textTheme.labelSmall),
            const SizedBox(height: 4),
            Text(
              s.allPaused ? 'Paused' : (s.speed > 0 ? formatSpeed(s.speed) : 'Connecting…'),
              style: theme.textTheme.headlineMedium?.copyWith(
                color: s.allPaused ? neu.warning : neu.textPrimary,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(height: 6),
            Row(children: [
              Icon(IconsaxPlusBroken.import_1, size: 15, color: neu.textTertiary),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  s.total > 0
                      ? '${formatBytes(s.received)} of ${formatBytes(s.total)}  ·  ${s.active} active'
                      : '${s.active} active',
                  style: theme.textTheme.bodySmall,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ]),
          ]),
        ),
      ]),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter({required this.value, required this.gradient, required this.track});

  final double value;
  final Gradient gradient;
  final Color track;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    const stroke = 7.0;
    final r = rect.deflate(stroke / 2);
    canvas.drawArc(
      r,
      0,
      math.pi * 2,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..color = track.withValues(alpha: 0.35),
    );
    if (value <= 0) return;
    canvas.drawArc(
      r,
      -math.pi / 2,
      math.pi * 2 * value,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round
        ..shader = gradient.createShader(rect),
    );
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.value != value;
}

class _CategoryChip extends StatelessWidget {
  const _CategoryChip({
    required this.label,
    required this.icon,
    required this.color,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(right: 10),
        child: NeuButton(
          selected: selected,
          depth: 0.55,
          radius: 13,
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
          onPressed: onTap,
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 16, color: color),
            const SizedBox(width: 7),
            Text(label,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  color: selected ? context.neu.textPrimary : context.neu.textSecondary,
                )),
          ]),
        ),
      );
}
