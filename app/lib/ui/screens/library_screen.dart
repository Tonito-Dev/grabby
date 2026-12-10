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
import '../widgets/mobile_list.dart';
import '../widgets/neu.dart';
import '../widgets/mini_player.dart';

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
    if (widget.compact) return _buildCompact(context);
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
                padding: EdgeInsets.fromLTRB(pad, 0, pad, widget.compact ? BottomInset.of(context) : 40),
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

  /// Phone layout, like the Files app: search, folders as a grouped list,
  /// then recent files. A folder opens in place with a back button.
  Widget _buildCompact(BuildContext context) {
    const pad = 16.0;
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
        final folder = _folder;
        final List<DownloadItem> items = searching
            ? all.where((i) => i.title.toLowerCase().contains(q) || i.filename.toLowerCase().contains(q)).toList()
            : folder != null
                ? all.where((i) => i.kind == folder).toList()
                : all.take(8).toList();
        // Folders with files first, then the empty ones, each in fixed order.
        final kinds = [
          ...FileKind.values.where((k) => (counts[k] ?? 0) > 0),
          ...FileKind.values.where((k) => (counts[k] ?? 0) == 0),
        ];

        final header = folder == null
            ? LargeTitle(
                title: 'Library',
                subtitle: Text(all.isEmpty ? 'No files yet' : '${all.length} file${all.length == 1 ? '' : 's'}  ·  ${formatBytes(totalBytes)}'),
              )
            : Row(children: [
                GestureDetector(
                  onTap: () => setState(() => _folder = null),
                  behavior: HitTestBehavior.opaque,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(0, 8, 10, 8),
                    child: Row(children: [
                      Icon(IconsaxPlusBroken.arrow_left_2, size: 20, color: neu.accent),
                      const SizedBox(width: 2),
                      Text('Library', style: TextStyle(fontSize: 16, color: neu.accent, fontWeight: FontWeight.w500)),
                    ]),
                  ),
                ),
              ]);

        return CustomScrollView(
          physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(pad + 4, 14, pad, 0),
              sliver: SliverToBoxAdapter(child: header),
            ),
            if (folder != null)
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(pad + 4, 6, pad, 0),
                sliver: SliverToBoxAdapter(
                  child: Row(children: [
                    FolderIcon(color: folder.color, glyph: folder.icon, size: 44),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(folder.folder, style: Theme.of(context).textTheme.headlineMedium),
                        Text(
                          items.isEmpty ? 'Empty' : '${items.length} file${items.length == 1 ? '' : 's'}  ·  ${formatBytes(sizes[folder] ?? 0)}',
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                      ]),
                    ),
                  ]),
                ),
              ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(pad, 18, pad, 0),
              sliver: SliverToBoxAdapter(
                child: NeuTextField(
                  hint: folder == null ? 'Search files' : 'Search ${folder.folder}',
                  height: 44,
                  onChanged: (v) => setState(() => _query = v),
                  prefix: Icon(IconsaxPlusBroken.search_normal_1, size: 18, color: neu.textTertiary),
                ),
              ),
            ),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(pad, 0, pad, BottomInset.of(context)),
              sliver: SliverList.list(children: [
                if (!searching && folder == null)
                  MobileSection(
                    label: 'Folders',
                    child: InsetGroup(dividerIndent: 66, children: [
                      for (final (n, k) in kinds.indexed)
                        Appear(
                          delay: Duration(milliseconds: 30 * n),
                          child: FolderRow(
                          kind: k,
                          count: counts[k] ?? 0,
                          bytes: sizes[k] ?? 0,
                          onTap: () => setState(() => _folder = k),
                        ),
                        ),
                    ]),
                  ),
                if (items.isNotEmpty)
                  MobileSection(
                    label: searching ? 'Results' : folder != null ? 'Files' : 'Recent',
                    child: InsetGroup(children: [
                      for (final i in items) DownloadRow(key: ValueKey(i.id), item: i, manager: m),
                    ]),
                  )
                else if (searching || folder != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 60),
                    child: EmptyState(
                      icon: searching ? IconsaxPlusBroken.search_status : IconsaxPlusBroken.folder_open,
                      title: searching ? 'No matches' : 'No files here yet',
                      message: searching ? 'Try another name.' : 'Finished downloads of this type appear here.',
                    ),
                  ),
              ]),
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
