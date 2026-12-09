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
import '../widgets/mobile_list.dart';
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
    if (widget.compact) return _buildCompact(context);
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

  /// Phone layout: a slim header, a live transfer card only while something
  /// is downloading, filter tabs, then grouped lists by state.
  Widget _buildCompact(BuildContext context) {
    const pad = 16.0;
    return ListenableBuilder(
      listenable: m,
      builder: (context, _) {
        final items = _visible();
        final groups = <(String, List<DownloadItem>)>[
          if (_filter == _Filter.all) ...[
            ('Downloading', items.where((i) => i.status.isActive).toList()),
            ('Completed', items.where((i) => i.status == DownloadStatus.completed).toList()),
            ('Failed', items.where((i) => i.status == DownloadStatus.failed || i.status == DownloadStatus.canceled).toList()),
          ] else
            ('', items),
        ].where((g) => g.$2.isNotEmpty).toList();

        return CustomScrollView(
          physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(pad + 4, 14, pad, 0),
              sliver: SliverToBoxAdapter(
                child: LargeTitle(
                  title: widget.category?.folder ?? 'Downloads',
                  subtitle: Text(_summary()),
                  trailing: [AddButton(onPressed: () => showAddDownload(context, m))],
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: ValueListenableBuilder<TransferStats>(
                valueListenable: m.stats,
                builder: (context, s, _) => AnimatedSize(
                  duration: const Duration(milliseconds: 250),
                  curve: Curves.easeOutCubic,
                  child: s.active == 0
                      ? const SizedBox(width: double.infinity)
                      : Padding(
                          padding: const EdgeInsets.fromLTRB(pad, 18, pad, 0),
                          child: _TransferCard(stats: s, manager: m),
                        ),
                ),
              ),
            ),
            if (m.items.isNotEmpty)
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(pad, 18, pad, 0),
                sliver: SliverToBoxAdapter(
                  child: NeuSegmented<_Filter>(
                    height: 38,
                    value: _filter,
                    onChanged: (f) => setState(() => _filter = f),
                    segments: {
                      _Filter.all: 'All',
                      _Filter.active: 'Active${_count(m.active)}',
                      _Filter.done: 'Done',
                      _Filter.failed: 'Failed${_count(m.failed)}',
                    },
                  ),
                ),
              ),
            if (items.isEmpty)
              SliverFillRemaining(hasScrollBody: false, child: _empty(context))
            else
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(pad, 0, pad, 28),
                sliver: SliverList.list(children: [
                  for (final (label, list) in groups)
                    MobileSection(
                      label: label.isEmpty ? '${list.length} item${list.length == 1 ? '' : 's'}' : '$label  ·  ${list.length}',
                      child: InsetGroup(children: [
                        for (final i in list) DownloadRow(key: ValueKey(i.id), item: i, manager: m),
                      ]),
                    ),
                ]),
              ),
          ],
        );
      },
    );
  }

  String _summary() {
    final s = m.stats.value;
    if (s.active == 0) {
      final n = m.completed.length;
      return n == 0 ? 'Nothing downloading' : '$n finished';
    }
    if (s.allPaused) return '${s.active} paused';
    return '${s.active - s.paused} downloading';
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
      padding: EdgeInsets.only(bottom: widget.compact ? 40 : 0),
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


/// Phone: live overall speed and progress, with one pause/resume control.
class _TransferCard extends StatelessWidget {
  const _TransferCard({required this.stats, required this.manager});
  final TransferStats stats;
  final DownloadManager manager;

  @override
  Widget build(BuildContext context) {
    final neu = context.neu;
    final s = stats;
    final paused = s.allPaused;
    final num = TextStyle(fontFeatures: const [FontFeature.tabularFigures()], color: neu.textPrimary);
    return InsetGroup(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(18, 16, 14, 16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(paused ? 'PAUSED' : 'DOWNLOAD SPEED',
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(color: paused ? neu.warning : null)),
                const SizedBox(height: 4),
                Text(
                  paused ? '${(s.progress * 100).round()}%' : formatSpeed(s.speed),
                  style: num.copyWith(fontSize: 28, fontWeight: FontWeight.w700, letterSpacing: -0.8, height: 1.1),
                ),
              ]),
            ),
            _PillButton(
              icon: paused ? Icons.play_arrow_rounded : Icons.pause_rounded,
              label: paused ? 'Resume all' : 'Pause all',
              onTap: paused ? manager.resumeAll : manager.pauseAll,
            ),
          ]),
          const SizedBox(height: 14),
          ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: SizedBox(
              height: 6,
              child: LinearProgressIndicator(
                value: s.total > 0 ? s.progress : null,
                color: paused ? neu.warning : neu.accent,
                backgroundColor: neu.shadowDark.withValues(alpha: neu.isDark ? 0.9 : 0.45),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Row(children: [
            Text('${formatBytes(s.received)} of ${formatBytes(s.total)}',
                style: num.copyWith(fontSize: 12.5, color: neu.textTertiary)),
            const Spacer(),
            Text('${s.active} file${s.active == 1 ? '' : 's'}${!paused && s.total > 0 ? '  ·  ${(s.progress * 100).round()}%' : ''}',
                style: num.copyWith(fontSize: 12.5, color: neu.textTertiary)),
          ]),
        ]),
      ),
    ]);
  }
}

class _PillButton extends StatelessWidget {
  const _PillButton({required this.icon, required this.label, required this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final neu = context.neu;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: neu.accent.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 17, color: neu.accent),
          const SizedBox(width: 6),
          Text(label, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: neu.accent)),
        ]),
      ),
    );
  }
}
