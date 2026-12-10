import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:iconsax_plus/iconsax_plus.dart';
import 'package:material_ui/material_ui.dart';

import '../../models/download_item.dart';
import '../../models/file_kind.dart';
import '../../models/media_info.dart';
import '../../services/download_manager.dart';
import '../../services/music/lyrics.dart';
import '../../services/music/track.dart';
import '../viewer/open_download.dart';
import 'common.dart';
import 'top_toast.dart';

/// Set by the home shell so music screens can download without a manager
/// being passed through every widget.
DownloadManager? songDownloads;

/// Opens the full download sheet (video, other qualities) for a link. Set by
/// the home shell.
void Function(BuildContext context, String url)? moreDownloadOptions;

/// The YouTube video id in a watch, short or music link, or null.
String? youtubeIdOf(String url) {
  final u = Uri.tryParse(url);
  if (u == null) return null;
  final host = u.host.replaceFirst('www.', '').replaceFirst('m.', '');
  if (host == 'youtu.be') return u.pathSegments.firstOrNull;
  if (!host.endsWith('youtube.com')) return null;
  if (u.queryParameters['v'] case final v?) return v;
  final seg = u.pathSegments;
  if (seg.length >= 2 && (seg[0] == 'shorts' || seg[0] == 'embed' || seg[0] == 'live')) return seg[1];
  return null;
}

/// Where a track's lyrics are saved: a downloaded file shares the copy of
/// the YouTube song it came from.
String? songLyricsKey(Track track) {
  final m = songDownloads;
  if (m == null || track.source != TrackSource.file) return null;
  for (final i in m.completed) {
    if (i.filePath != track.ref) continue;
    final id = youtubeIdOf(i.sourceUrl);
    return id == null ? null : 'youtube:$id';
  }
  return null;
}

/// Downloaded songs keep their lyrics on the phone, for offline listening.
bool songIsDownloaded(Track track) => track.source == TrackSource.file || songLocalFile(track) != null;

/// Saves the lyrics of a finished YouTube download, so they show offline.
void keepLyricsFor(DownloadItem item) {
  if (item.status != DownloadStatus.completed) return;
  if (item.kind != FileKind.audio && item.kind != FileKind.video) return;
  final id = youtubeIdOf(item.sourceUrl);
  if (id == null) return;
  final (artist, title) = cleanSongTitle(item.title, '');
  unawaited(LyricsService.keep(Track(source: TrackSource.youtube, ref: id, title: title, artist: artist.isEmpty ? null : artist)));
}

/// The finished file of [track] on the phone (sound preferred, a video with
/// sound otherwise), or null.
String? songLocalFile(Track track) {
  final m = songDownloads;
  if (m == null || !track.isYouTube) return null;
  final key = 'v=${track.ref}';
  String? video;
  for (final i in m.completed) {
    final path = i.filePath;
    if (path == null || !i.sourceUrl.contains(key) || !File(path).existsSync()) continue;
    if (i.kind == FileKind.audio) return path;
    if (i.kind == FileKind.video) video ??= path;
  }
  return video;
}

/// For a song that is already downloaded: it plays offline, and other
/// formats (video, another quality) can still be downloaded.
void showDownloadedSongSheet(BuildContext context, Track track) {
  final m = songDownloads;
  final item = m == null ? null : songDownloadItem(m, track);
  showActionSheet(
    context,
    title: track.title,
    subtitle: 'Downloaded · plays from your phone, no data used',
    actions: [
      if (m != null && item != null)
        SheetAction(IconsaxPlusBroken.folder_open, 'Open the file', () => openDownload(context, m, item)),
      if (moreDownloadOptions != null && track.watchUrl != null)
        SheetAction(IconsaxPlusBroken.video_square, 'Download video or other quality', () => moreDownloadOptions!(context, track.watchUrl!)),
    ],
  );
}

/// Where a song stands in Downloads.
enum SongDownloadState { none, preparing, downloading, done, failed }

/// Tracks songs being looked up (before a download item exists).
final _preparing = ValueNotifier<Set<String>>({});

/// The newest download of [track], if any.
DownloadItem? songDownloadItem(DownloadManager m, Track track) {
  if (!track.isYouTube) return null;
  final key = 'v=${track.ref}';
  for (final i in m.items) {
    if (i.sourceUrl.contains(key) && i.kind == FileKind.audio) return i;
  }
  for (final i in m.items) {
    if (i.sourceUrl.contains(key)) return i;
  }
  return null;
}

SongDownloadState songDownloadState(DownloadManager m, Track track) {
  if (!track.isYouTube) return SongDownloadState.done; // a file on the phone
  if (_preparing.value.contains(track.id)) return SongDownloadState.preparing;
  final item = songDownloadItem(m, track);
  if (item == null) return SongDownloadState.none;
  return switch (item.status) {
    // Done only while the file is still on the phone.
    DownloadStatus.completed => songLocalFile(track) != null ? SongDownloadState.done : SongDownloadState.none,
    DownloadStatus.failed || DownloadStatus.canceled => SongDownloadState.failed,
    _ => SongDownloadState.downloading,
  };
}

/// One tap: downloads the song's best audio (M4A) straight away, with a
/// popup that follows it. No format sheet.
Future<void> downloadSong(BuildContext context, Track track) async {
  final m = songDownloads;
  final url = track.watchUrl;
  if (m == null || url == null) return;
  final existing = songDownloadItem(m, track);
  if (existing != null && existing.status == DownloadStatus.completed && songLocalFile(track) != null) {
    showDownloadedSongSheet(context, track);
    return;
  }
  if (existing != null && existing.status.isActive) {
    _follow(context, m, existing);
    return;
  }
  if (_preparing.value.contains(track.id)) return;
  HapticFeedback.lightImpact();
  _preparing.value = {..._preparing.value, track.id};
  showTopToast(context, 'Getting “${track.title}” ready…', icon: IconsaxPlusBroken.music);
  try {
    final info = await m.resolver.resolve(url);
    final audio = info.formats.where((f) => f.type == FormatType.audio).toList();
    final format = audio.where((f) => f.extension == 'm4a').firstOrNull ?? audio.firstOrNull;
    if (format == null) throw Exception('no audio');
    // Name the file after the song, not the video ("Artist - Title.m4a").
    final name = [if ((track.artist ?? '').isNotEmpty) track.artist!, track.title].join(' - ');
    final item = await m.add(
      info,
      MediaFormat(
        id: format.id,
        type: format.type,
        label: format.label,
        detail: format.detail,
        extension: format.extension,
        filename: '$name.${format.extension}',
        downloadUrl: format.downloadUrl,
        size: format.size,
        acceptsRanges: format.acceptsRanges,
        headers: format.headers,
      ),
    );
    // Fetch the lyrics now, while online, so they are there with the file.
    unawaited(LyricsService.keep(track));
    if (context.mounted) _follow(context, m, item);
  } catch (_) {
    if (context.mounted) {
      showTopToast(context, 'Could not download “${track.title}”. Try again.',
          icon: IconsaxPlusBroken.danger, actionLabel: 'Retry', onAction: () => downloadSong(context, track));
    }
  } finally {
    _preparing.value = {..._preparing.value}..remove(track.id);
  }
}

void _follow(BuildContext context, DownloadManager m, DownloadItem item) {
  showDownloadToast(context, item, onOpen: () => openDownload(context, m, item), onRetry: () => m.retry(item));
}

/// A download button that shows where the song is: an arrow, a ring that
/// fills while it downloads, then a tick once it is saved.
class SongDownloadButton extends StatelessWidget {
  const SongDownloadButton({super.key, required this.track, this.size = 44, this.color = Colors.white, this.background});

  final Track track;
  final double size;
  final Color color;
  final Color? background;

  @override
  Widget build(BuildContext context) {
    final m = songDownloads;
    if (m == null || !track.isYouTube) return SizedBox.square(dimension: size);
    return ListenableBuilder(
      listenable: Listenable.merge([m, _preparing]),
      builder: (context, _) => ListenableBuilder(
        listenable: songDownloadItem(m, track) ?? m,
        builder: (context, _) => _button(context, m),
      ),
    );
  }

  Widget _button(BuildContext context, DownloadManager m) {
        final state = songDownloadState(m, track);
        final item = songDownloadItem(m, track);
        final accent = Theme.of(context).colorScheme.primary;
        return Semantics(
          button: true,
          label: switch (state) {
            SongDownloadState.done => 'Downloaded',
            SongDownloadState.downloading || SongDownloadState.preparing => 'Downloading',
            _ => 'Download',
          },
          child: GestureDetector(
            onTap: () {
              if (state == SongDownloadState.done) {
                showDownloadedSongSheet(context, track);
                return;
              }
              if (state == SongDownloadState.failed && item != null) {
                m.retry(item);
                _follow(context, m, item);
                return;
              }
              downloadSong(context, track);
            },
            child: Container(
              width: size,
              height: size,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: state == SongDownloadState.done ? accent.withValues(alpha: 0.22) : (background ?? Colors.white.withValues(alpha: 0.12)),
              ),
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 280),
                transitionBuilder: (child, a) => ScaleTransition(scale: a, child: FadeTransition(opacity: a, child: child)),
                child: switch (state) {
                  SongDownloadState.done => Icon(IconsaxPlusBold.tick_circle, key: const ValueKey('done'), color: accent, size: size * 0.5),
                  SongDownloadState.failed => Icon(IconsaxPlusBroken.refresh, key: const ValueKey('failed'), color: color, size: size * 0.46),
                  SongDownloadState.none => Icon(IconsaxPlusBroken.import_2, key: const ValueKey('none'), color: color, size: size * 0.46),
                  _ => _Progress(key: const ValueKey('progress'), item: item, size: size, color: accent),
                },
              ),
            ),
          ),
        );
  }
}

/// A ring that fills with the download, and the percentage inside.
class _Progress extends StatelessWidget {
  const _Progress({super.key, required this.item, required this.size, required this.color});
  final DownloadItem? item;
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final i = item;
    Widget ring(double? value) => Stack(alignment: Alignment.center, children: [
          SizedBox.square(
            dimension: size - 8,
            child: CircularProgressIndicator(
              value: value,
              strokeWidth: 2.6,
              strokeCap: StrokeCap.round,
              color: color,
              backgroundColor: Colors.white.withValues(alpha: 0.15),
            ),
          ),
          if (value != null && value > 0)
            Text('${(value * 100).round()}',
                style: TextStyle(color: Colors.white, fontSize: math.max(9, size * 0.24), fontWeight: FontWeight.w700))
          else
            Icon(IconsaxPlusBroken.arrow_down, color: Colors.white70, size: size * 0.36),
        ]);
    if (i == null) return ring(null);
    return ListenableBuilder(
      listenable: i,
      builder: (_, _) => ring(i.hasKnownSize && i.status == DownloadStatus.running ? i.progress : null),
    );
  }
}

/// A small tick or ring beside a song in a list, when it is downloaded or
/// downloading; nothing otherwise.
class SongDownloadBadge extends StatelessWidget {
  const SongDownloadBadge({super.key, required this.track});
  final Track track;

  @override
  Widget build(BuildContext context) {
    final m = songDownloads;
    if (m == null || !track.isYouTube) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: Listenable.merge([m, _preparing]),
      builder: (context, _) => ListenableBuilder(
        listenable: songDownloadItem(m, track) ?? m,
        builder: (context, _) => _badge(context, m),
      ),
    );
  }

  Widget _badge(BuildContext context, DownloadManager m) {
        final accent = Theme.of(context).colorScheme.primary;
        final state = songDownloadState(m, track);
        final item = songDownloadItem(m, track);
        return AnimatedSwitcher(
          duration: const Duration(milliseconds: 250),
          child: switch (state) {
            SongDownloadState.done => Padding(
                key: const ValueKey('done'),
                padding: const EdgeInsets.only(left: 6),
                child: Icon(IconsaxPlusBold.tick_circle, color: accent, size: 17),
              ),
            SongDownloadState.preparing || SongDownloadState.downloading => Padding(
                key: const ValueKey('busy'),
                padding: const EdgeInsets.only(left: 6),
                child: SizedBox.square(
                  dimension: 15,
                  child: item == null
                      ? CircularProgressIndicator(strokeWidth: 2, color: accent)
                      : ListenableBuilder(
                          listenable: item,
                          builder: (_, _) => CircularProgressIndicator(
                            strokeWidth: 2,
                            color: accent,
                            value: item.hasKnownSize ? item.progress : null,
                            backgroundColor: accent.withValues(alpha: 0.2),
                          ),
                        ),
                ),
              ),
            _ => const SizedBox.shrink(key: ValueKey('none')),
          },
        );
  }
}
