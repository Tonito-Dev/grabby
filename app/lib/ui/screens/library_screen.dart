import 'package:flutter/services.dart';
import 'package:iconsax_plus/iconsax_plus.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/platform.dart';
import '../../models/download_item.dart';
import '../../models/file_kind.dart';
import '../../services/download_manager.dart';
import '../theme/neu_theme.dart';
import '../widgets/common.dart';
import '../widgets/download_tile.dart';
import '../widgets/neu.dart';

/// Finished files, grouped by type, with search.
class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key, required this.manager, required this.compact});

  final DownloadManager manager;
  final bool compact;

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  FileKind? _kind;
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final pad = widget.compact ? 20.0 : 36.0;
    final m = widget.manager;
    return ListenableBuilder(
      listenable: m,
      builder: (context, _) {
        final all = m.completed.toList();
        final q = _query.toLowerCase();
        final items = all
            .where((i) => _kind == null || i.kind == _kind)
            .where((i) => q.isEmpty || i.title.toLowerCase().contains(q) || i.filename.toLowerCase().contains(q))
            .toList();
        final kinds = <FileKind, int>{};
        var totalBytes = 0;
        for (final i in all) {
          kinds[i.kind] = (kinds[i.kind] ?? 0) + 1;
          totalBytes += i.total;
        }

        return CustomScrollView(
          physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
          slivers: [
            SliverPadding(
              padding: EdgeInsets.fromLTRB(pad, widget.compact ? 16 : 36, pad, 0),
              sliver: SliverToBoxAdapter(
                child: LargeTitle(
                  title: 'Library',
                  subtitle: Text(all.isEmpty
                      ? 'Your finished downloads live here'
                      : '${all.length} file${all.length == 1 ? '' : 's'}  ·  ${formatBytes(totalBytes)}'),
                  trailing: [
                    if (Platforms.isDesktop)
                      NeuIconButton(
                        icon: IconsaxPlusBroken.folder_open,
                        tooltip: 'Open downloads folder',
                        onPressed: m.openDownloadsFolder,
                      ),
                  ],
                ),
              ),
            ),
            if (all.isNotEmpty) ...[
              SliverPadding(
                padding: EdgeInsets.fromLTRB(pad, 22, pad, 0),
                sliver: SliverToBoxAdapter(
                  child: _StorageCard(kinds: kinds, total: all.length),
                ),
              ),
              SliverPadding(
                padding: EdgeInsets.fromLTRB(pad, 22, pad, 0),
                sliver: SliverToBoxAdapter(
                  child: NeuTextField(
                    hint: 'Search files',
                    height: 50,
                    onChanged: (v) => setState(() => _query = v),
                    prefix: Icon(IconsaxPlusBroken.search_normal_1, size: 19, color: context.neu.textTertiary),
                  ),
                ),
              ),
              SliverToBoxAdapter(
                child: SizedBox(
                  height: 76,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    physics: const BouncingScrollPhysics(),
                    padding: EdgeInsets.fromLTRB(pad, 18, pad, 14),
                    children: [
                      _KindChip(
                        label: 'All',
                        icon: IconsaxPlusBroken.category,
                        color: context.neu.accent,
                        selected: _kind == null,
                        onTap: () => setState(() => _kind = null),
                      ),
                      for (final k in FileKind.values)
                        if (kinds.containsKey(k))
                          _KindChip(
                            label: '${k.label}s',
                            icon: k.icon,
                            color: k.color,
                            selected: _kind == k,
                            onTap: () => setState(() => _kind = _kind == k ? null : k),
                          ),
                    ],
                  ),
                ),
              ),
            ],
            if (items.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: Padding(
                  padding: EdgeInsets.only(bottom: widget.compact ? 110 : 0),
                  child: all.isEmpty
                      ? const EmptyState(
                          icon: IconsaxPlusBroken.folder_2,
                          title: 'Library is empty',
                          message: 'Videos, music and files you download will be collected here.',
                        )
                      : const EmptyState(
                          icon: IconsaxPlusBroken.search_status,
                          title: 'No matches',
                          message: 'Try a different search or filter.',
                        ),
                ),
              )
            else
              SliverPadding(
                padding: EdgeInsets.fromLTRB(pad, 4, pad, widget.compact ? 130 : 40),
                sliver: _grid(items, m),
              ),
          ],
        );
      },
    );
  }

  Widget _grid(List<DownloadItem> items, DownloadManager m) {
    return SliverLayoutBuilder(builder: (context, c) {
      final columns = (c.crossAxisExtent / 520).floor().clamp(1, 3);
      if (columns == 1) {
        return SliverList.separated(
          itemCount: items.length,
          separatorBuilder: (_, _) => const SizedBox(height: 16),
          itemBuilder: (context, i) => DownloadTile(key: ValueKey(items[i].id), item: items[i], manager: m),
        );
      }
      return SliverGrid.builder(
        itemCount: items.length,
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: columns,
          mainAxisSpacing: 16,
          crossAxisSpacing: 18,
          mainAxisExtent: 86,
        ),
        itemBuilder: (context, i) => DownloadTile(key: ValueKey(items[i].id), item: items[i], manager: m),
      );
    });
  }
}

class _KindChip extends StatelessWidget {
  const _KindChip({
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
        padding: const EdgeInsets.only(right: 12),
        child: NeuButton(
          selected: selected,
          depth: 0.6,
          radius: 14,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          onPressed: () {
            HapticFeedback.selectionClick();
            onTap();
          },
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 17, color: color),
            const SizedBox(width: 8),
            Text(label,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  color: selected ? context.neu.textPrimary : context.neu.textSecondary,
                )),
          ]),
        ),
      );
}

/// Breakdown of the library by file type as a segmented bar.
class _StorageCard extends StatelessWidget {
  const _StorageCard({required this.kinds, required this.total});

  final Map<FileKind, int> kinds;
  final int total;

  @override
  Widget build(BuildContext context) {
    final neu = context.neu;
    final theme = Theme.of(context);
    final entries = kinds.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    return Neu(
      radius: 26,
      padding: const EdgeInsets.all(18),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Neu(
          inset: true,
          radius: 10,
          height: 14,
          depth: 0.5,
          padding: const EdgeInsets.all(3),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: Row(children: [
              for (final e in entries)
                Expanded(
                  flex: e.value,
                  child: Container(
                    margin: const EdgeInsets.symmetric(horizontal: 1),
                    color: e.key.color,
                  ),
                ),
            ]),
          ),
        ),
        const SizedBox(height: 14),
        Wrap(spacing: 18, runSpacing: 8, children: [
          for (final e in entries)
            Row(mainAxisSize: MainAxisSize.min, children: [
              Container(
                width: 9,
                height: 9,
                decoration: BoxDecoration(color: e.key.color, shape: BoxShape.circle),
              ),
              const SizedBox(width: 7),
              Text('${e.key.label}s', style: theme.textTheme.labelMedium?.copyWith(color: neu.textPrimary)),
              const SizedBox(width: 4),
              Text('${e.value}', style: theme.textTheme.labelMedium),
            ]),
        ]),
      ]),
    );
  }
}
