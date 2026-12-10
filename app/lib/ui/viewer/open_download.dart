import 'package:iconsax_plus/iconsax_plus.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../models/download_item.dart';
import '../../models/file_kind.dart';
import '../../services/download_manager.dart';
import '../theme/neu_theme.dart';
import '../widgets/common.dart';
import 'image_viewer_screen.dart';
import 'media_player_screen.dart';
import '../screens/music_screen.dart';

/// Opens a finished download: videos and music in grabby's player, photos in
/// the viewer, anything else in the system's default app.
Future<void> openDownload(BuildContext context, DownloadManager manager, DownloadItem item) async {
  if (item.status != DownloadStatus.completed) return;
  if (!await manager.fileExists(item)) {
    if (context.mounted) {
      showToast(context, 'The file was moved or deleted.', icon: IconsaxPlusBroken.warning_2, iconColor: context.neu.warning);
    }
    return;
  }
  if (!context.mounted) return;

  // Everything of the same kind that is still on disk, newest first like the list.
  Future<List<DownloadItem>> siblings(bool Function(DownloadItem) test) async {
    final list = <DownloadItem>[];
    for (final i in manager.completed.where(test)) {
      if (i.id == item.id || await manager.fileExists(i)) list.add(i);
    }
    if (!list.any((i) => i.id == item.id)) list.insert(0, item);
    return list;
  }

  final kind = item.kind;
  if (kind == FileKind.audio && await playDownloadedMusic(context, manager, item)) return;
  if (!context.mounted) return;
  final navigator = Navigator.of(context, rootNavigator: true);
  if ((kind == FileKind.video || kind == FileKind.audio) && MediaPlayerScreen.supported) {
    final queue = await siblings((i) => i.kind == kind);
    await navigator.push(_fade(MediaPlayerScreen(manager: manager, queue: queue, index: queue.indexWhere((i) => i.id == item.id))));
  } else if (kind == FileKind.image && _viewable(item.filename)) {
    final images = await siblings((i) => i.kind == FileKind.image && _viewable(i.filename));
    await navigator.push(_fade(ImageViewerScreen(manager: manager, images: images, index: images.indexWhere((i) => i.id == item.id)), opaque: false));
  } else {
    await manager.openFile(item);
  }
}

bool _viewable(String filename) => const {'jpg', 'jpeg', 'png', 'gif', 'webp', 'bmp'}.contains(fileExtension(filename));

PageRoute<void> _fade(Widget page, {bool opaque = true}) => PageRouteBuilder<void>(
      opaque: opaque,
      transitionDuration: const Duration(milliseconds: 280),
      reverseTransitionDuration: const Duration(milliseconds: 220),
      pageBuilder: (_, _, _) => page,
      transitionsBuilder: (_, a, _, child) {
        final curved = CurvedAnimation(parent: a, curve: Curves.easeOutCubic);
        return FadeTransition(
          opacity: curved,
          child: ScaleTransition(scale: Tween(begin: 0.96, end: 1.0).animate(curved), child: child),
        );
      },
    );
