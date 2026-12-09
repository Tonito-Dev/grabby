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
import '../widgets/file_icons.dart';
import '../widgets/neu.dart';

/// Finished files, browsed by category folder (Video, Music, Compressed…).
class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key, required this.manager, required this.compact});

  final DownloadManager manager;
  final bool compact;

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  FileKind? _folder;
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final pad = widget.compact ? 20.0 : 36.0;
    final m = widget.manager;
    final neu = context.neu;
    return ListenableBuilder(
      listenable: m,
      builder: (context, _) {
        final all = m.completed.toList();
        final counts = <FileKind, int>{};
        final sizes = <FileKind, int>{};
        var totalBytes = 0;
        for (final i in all) {
          counts[i.kind] = (counts[i.kind] ?? 0) + 1;
          sizes[i.kind] = (sizes[i.kind] ?? 0) + i.total;
          totalBytes += i.total;
        }
        final q = _query.toLowerCase();
        final searching = q.isNotEmpty;
        final List<DownloadItem> items;
        if (searching) {
          items = all
              .where((i) => i.title.toLowerCase().contains(q) || i.filename.toLowerCase().contains(q))
              .toList();
        } else if (_folder != null) {
          items = all.where((i) => i.kind == _folder).toList();
        } else {
          items = all.take(12).toList();
        }

        return CustomScrollView(
          physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
          slivers: [
            SliverPadding(
              padding: EdgeInsets.fromLTRB(pad, widget.compact ? 16 : 36, pad, 0),
              sliver: SliverToBoxAdapter(child: _header(context, all.length, totalBytes, m)),
            ),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(pad, 20, pad, 0),
              sliver: SliverToBoxAdapter(
                child: NeuTextField(
                  hint: 'Search downloads',
                  height: 46,
                  onChanged: (v) => setState(() => _query = v),
                  prefix: Icon(IconsaxPlusBroken.search_normal_1, size: 18, color: neu.textTertiary),
                ),
              ),
            ),
            if (!searching && _folder == null) ...[
              SliverPadding(
                padding: EdgeInsets.fromLTRB(pad, 26, pad, 0),
                sliver: const SliverToBoxAdapter(child: SectionLabel('Folders')),
              ),
              SliverPadding(
                padding: EdgeInsets.symmetric(horizontal: pad),
                sliver: SliverLayoutBuilder(builder: (context, c) {
                  final columns = (c.crossAxisExtent / 200).floor().clamp(2, 7);
                  return SliverGrid.builder(
                    itemCount: FileKind.values.length,
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: columns,
                      mainAxisSpacing: 16,
                      crossAxisSpacing: 16,
                      mainAxisExtent: 128,
                    ),
                    itemBuilder: (context, i) {
                      final k = FileKind.values[i];
                      return _FolderCard(
                        kind: k,
                        count: counts[k] ?? 0,
                        bytes: sizes[k] ?? 0,
                        onTap: () => setState(() => _folder = k),
                      );
                    },
                  );
                }),
              ),
            ],
            SliverPadding(
              padding: EdgeInsets.fromLTRB(pad, 28, pad, 0),
              sliver: SliverToBoxAdapter(
                child: SectionLabel(
                  searching
                      ? 'Results'
                      : _folder != null
                          ? '${items.length} file${items.length == 1 ? '' : 's'}'
                          : 'Recent',
                ),
              ),
            ),
            if (items.isEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(pad, 30, pad, widget.compact ? 140 : 40),
                  child: EmptyState(
                    icon: searching ? IconsaxPlusBroken.search_status : IconsaxPlusBroken.folder_open,
                    title: searching ? 'No matches' : 'No files yet',
                    message: searching
                        ? 'Try another name.'
                        : 'Finished downloads appear here, sorted into folders by type.',
                  ),
                ),
              )
            else
              SliverPadding(
                padding: EdgeInsets.fromLTRB(pad, 0, pad, widget.compact ? 130 : 40),
                sliver: SliverList.separated(
                  itemCount: items.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 12),
                  itemBuilder: (context, i) =>
                      DownloadTile(key: ValueKey(items[i].id), item: items[i], manager: m),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _header(BuildContext context, int count, int bytes, DownloadManager m) {
    final theme = Theme.of(context);
    final neu = context.neu;
    final folder = _folder;
    if (folder == null) {
      return LargeTitle(
        title: 'Library',
        subtitle: Text(count == 0 ? 'No files yet' : '$count files  ·  ${formatBytes(bytes)}'),
        trailing: [
          if (Platforms.isDesktop)
            NeuIconButton(
              icon: IconsaxPlusBroken.folder_open,
              tooltip: 'Open downloads folder',
              onPressed: m.openDownloadsFolder,
            ),
        ],
      );
    }
    return Row(children: [
      NeuIconButton(
        icon: IconsaxPlusBroken.arrow_left_2,
        tooltip: 'Back',
        onPressed: () => setState(() => _folder = null),
      ),
      const SizedBox(width: 16),
      FolderIcon(color: folder.color, glyph: folder.icon, size: 40),
      const SizedBox(width: 14),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Library', style: theme.textTheme.bodySmall?.copyWith(color: neu.textTertiary)),
          Text(folder.folder, style: theme.textTheme.headlineMedium),
        ]),
      ),
      if (Platforms.isDesktop)
        NeuIconButton(
          icon: IconsaxPlusBroken.folder_open,
          tooltip: 'Show in file manager',
          onPressed: () => m.openDownloadsFolder(folder),
        ),
    ]);
  }
}

class _FolderCard extends StatelessWidget {
  const _FolderCard({required this.kind, required this.count, required this.bytes, required this.onTap});

  final FileKind kind;
  final int count;
  final int bytes;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final neu = context.neu;
    final empty = count == 0;
    return NeuButton(
      onPressed: onTap,
      radius: 20,
      depth: 0.7,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
      child: SizedBox(
        width: double.infinity,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Opacity(
            opacity: empty ? 0.45 : 1,
            child: FolderIcon(color: kind.color, glyph: kind.icon, size: 50),
          ),
          const Spacer(),
          Text(kind.folder, style: theme.textTheme.titleSmall),
          const SizedBox(height: 2),
          Text(
            empty ? 'Empty' : '$count file${count == 1 ? '' : 's'}  ·  ${formatBytes(bytes)}',
            style: theme.textTheme.bodySmall?.copyWith(color: neu.textTertiary, fontSize: 12),
          ),
        ]),
      ),
    );
  }
}
