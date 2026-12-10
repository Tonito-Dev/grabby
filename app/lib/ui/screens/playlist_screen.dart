import 'dart:async';

import 'package:flutter/services.dart';
import 'package:iconsax_plus/iconsax_plus.dart';
import 'package:material_ui/material_ui.dart';

import '../../models/media_info.dart';
import '../../services/download_manager.dart';
import '../../services/music/music_player.dart';
import '../../services/music/track.dart';
import '../../services/music/youtube_music.dart';
import '../theme/neu_theme.dart';
import '../widgets/common.dart';
import '../widgets/glass.dart';
import '../widgets/mini_player.dart';
import '../widgets/mobile_list.dart';
import 'music_screen.dart' show SongRow, showSongActions;

/// Opens a YouTube playlist by id or link.
Future<void> openPlaylist(BuildContext context, DownloadManager manager, String id, {PlaylistSummary? summary}) {
  return Navigator.of(context).push(MaterialPageRoute<void>(
    builder: (_) => PlaylistScreen(manager: manager, id: id, summary: summary),
  ));
}

/// A playlist in search results: cover, title and song count.
class PlaylistCard extends StatelessWidget {
  const PlaylistCard({super.key, required this.playlist, required this.onTap});
  final PlaylistSummary playlist;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final neu = context.neu;
    final theme = Theme.of(context);
    return GestureDetector(
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: SizedBox(
        width: 150,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Stack(children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: Container(
                width: 150,
                height: 150,
                color: neu.accent.withValues(alpha: 0.12),
                child: playlist.thumb == null
                    ? Icon(IconsaxPlusBroken.music_playlist, color: neu.accent, size: 40)
                    : Image.network(playlist.thumb!, fit: BoxFit.cover, cacheWidth: 450, errorBuilder: (_, _, _) => Icon(IconsaxPlusBroken.music_playlist, color: neu.accent, size: 40)),
              ),
            ),
            if (playlist.count != null)
              Positioned(
                right: 8,
                bottom: 8,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.65), borderRadius: BorderRadius.circular(10)),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(IconsaxPlusBroken.music_playlist, color: Colors.white, size: 12),
                    const SizedBox(width: 4),
                    Text('${playlist.count}', style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w700)),
                  ]),
                ),
              ),
          ]),
          const SizedBox(height: 8),
          Text(playlist.title, maxLines: 2, overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600, height: 1.25)),
        ]),
      ),
    );
  }
}

/// A playlist's songs, with Play, Shuffle and Download all.
class PlaylistScreen extends StatefulWidget {
  const PlaylistScreen({super.key, required this.manager, required this.id, this.summary});
  final DownloadManager manager;
  final String id;
  final PlaylistSummary? summary;

  @override
  State<PlaylistScreen> createState() => _PlaylistScreenState();
}

class _PlaylistScreenState extends State<PlaylistScreen> {
  final _yt = YouTubeMusic();
  PlaylistContent? _content;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _yt.close();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final c = await _yt.playlist(widget.id);
      if (mounted) setState(() => _content = c);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString().contains('Socket') || e.toString().contains('Timeout')
          ? 'No connection. Check your internet and try again.'
          : 'This playlist could not be opened. It may be private.');
    }
  }

  Future<void> _play(int index, {bool shuffle = false}) async {
    final p = Music.player;
    final tracks = _content?.tracks ?? const <Track>[];
    if (p == null || tracks.isEmpty) return;
    HapticFeedback.selectionClick();
    if (shuffle != p.shuffle) await p.toggleShuffle();
    await p.playTracks(tracks, start: shuffle ? 0 : index);
  }

  void _downloadAll() {
    final tracks = _content?.tracks ?? const <Track>[];
    if (tracks.isEmpty) return;
    void go(PlaylistDownload kind) => unawaited(downloadPlaylist(context, widget.manager, tracks, kind));
    showActionSheet(
      context,
      title: 'Download ${tracks.length} songs',
      subtitle: 'Each one is added to Downloads',
      actions: [
        SheetAction(IconsaxPlusBroken.music, 'Audio · M4A, best quality', () => go(PlaylistDownload.audio)),
        SheetAction(IconsaxPlusBroken.video, 'Video · 1080p', () => go(PlaylistDownload.video1080)),
        SheetAction(IconsaxPlusBroken.video, 'Video · 720p', () => go(PlaylistDownload.video720)),
        SheetAction(IconsaxPlusBroken.video, 'Video · 360p, smallest', () => go(PlaylistDownload.video360)),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final neu = context.neu;
    final theme = Theme.of(context);
    final s = _content?.summary ?? widget.summary;
    final tracks = _content?.tracks;
    return AmbientBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: Stack(children: [
          CustomScrollView(slivers: [
            SliverSafeArea(
              bottom: false,
              sliver: SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(8, 4, 20, 0),
                  child: Row(children: [
                    IconButton(
                      tooltip: 'Back',
                      onPressed: () => Navigator.of(context).maybePop(),
                      icon: Icon(IconsaxPlusBroken.arrow_left_2, color: neu.textPrimary),
                    ),
                    const Spacer(),
                    if (s != null)
                      IconButton(
                        tooltip: 'Copy link',
                        onPressed: () {
                          Clipboard.setData(ClipboardData(text: s.url));
                          showToast(context, 'Link copied', icon: IconsaxPlusBroken.tick_circle);
                        },
                        icon: Icon(IconsaxPlusBroken.link_2, color: neu.textSecondary),
                      ),
                  ]),
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                child: Column(children: [
                  Hero(
                    tag: 'playlist-${widget.id}',
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(22),
                      child: Container(
                        width: 210,
                        height: 210,
                        decoration: BoxDecoration(color: neu.accent.withValues(alpha: 0.12)),
                        child: s?.thumb == null
                            ? Icon(IconsaxPlusBroken.music_playlist, color: neu.accent, size: 64)
                            : Image.network(s!.thumb!, fit: BoxFit.cover, cacheWidth: 630, errorBuilder: (_, _, _) => const SizedBox.shrink()),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(s?.title ?? 'Playlist', textAlign: TextAlign.center, maxLines: 3, overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
                  const SizedBox(height: 4),
                  Text(
                    [if (s?.author != null) s!.author!, if (tracks != null) '${tracks.length} songs' else if (s?.count != null) '${s!.count} songs'].join(' · '),
                    style: theme.textTheme.bodyMedium?.copyWith(color: neu.textTertiary),
                  ),
                  const SizedBox(height: 18),
                  Row(children: [
                    Expanded(child: _BigButton(icon: IconsaxPlusBold.play, label: 'Play', filled: true, onTap: tracks == null ? null : () => _play(0))),
                    const SizedBox(width: 10),
                    Expanded(child: _BigButton(icon: IconsaxPlusBroken.shuffle, label: 'Shuffle', onTap: tracks == null ? null : () => _play(0, shuffle: true))),
                    const SizedBox(width: 10),
                    Expanded(child: _BigButton(icon: IconsaxPlusBroken.import_2, label: 'Download', onTap: tracks == null ? null : _downloadAll)),
                  ]),
                  const SizedBox(height: 18),
                ]),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              sliver: SliverToBoxAdapter(child: _list(tracks)),
            ),
            SliverToBoxAdapter(child: SizedBox(height: 120 + MediaQuery.paddingOf(context).bottom)),
          ]),
          Positioned(
            left: 16,
            right: 16,
            bottom: 12 + MediaQuery.paddingOf(context).bottom,
            child: const MiniPlayer(),
          ),
        ]),
      ),
    );
  }

  Widget _list(List<Track>? tracks) {
    final neu = context.neu;
    if (_error != null) {
      return Glass.frosted(
        padding: const EdgeInsets.all(18),
        child: Column(children: [
          Text(_error!, textAlign: TextAlign.center, style: TextStyle(color: neu.textSecondary)),
          TextButton(onPressed: _load, child: Text('Try again', style: TextStyle(color: neu.accent))),
        ]),
      );
    }
    if (tracks == null) {
      return Padding(
        padding: const EdgeInsets.all(30),
        child: Center(child: SizedBox.square(dimension: 26, child: CircularProgressIndicator(strokeWidth: 2.4, color: neu.accent))),
      );
    }
    if (tracks.isEmpty) {
      return Glass.frosted(
        padding: const EdgeInsets.all(18),
        child: Text('This playlist has no playable songs.', style: TextStyle(color: neu.textSecondary)),
      );
    }
    return InsetGroup(children: [
      for (final (i, t) in tracks.indexed)
        SongRow(track: t, onTap: () => _play(i), onMore: () => showSongActions(context, widget.manager, t)),
    ]);
  }
}

class _BigButton extends StatelessWidget {
  const _BigButton({required this.icon, required this.label, required this.onTap, this.filled = false});
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final neu = context.neu;
    final fg = filled ? Colors.white : neu.accent;
    return Opacity(
      opacity: onTap == null ? 0.5 : 1,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          height: 46,
          decoration: BoxDecoration(
            color: filled ? neu.accent : neu.accent.withValues(alpha: 0.13),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(icon, color: fg, size: 18),
            const SizedBox(width: 7),
            Text(label, style: TextStyle(color: fg, fontWeight: FontWeight.w700, fontSize: 14)),
          ]),
        ),
      ),
    );
  }
}

enum PlaylistDownload { audio, video1080, video720, video360 }

/// Adds every song of a playlist to Downloads in the chosen format. Songs are
/// looked up one at a time in the background; the list keeps working.
Future<void> downloadPlaylist(BuildContext context, DownloadManager manager, List<Track> tracks, PlaylistDownload kind) async {
  final messenger = context;
  showToast(messenger, 'Adding ${tracks.length} songs to Downloads…', icon: IconsaxPlusBroken.import_2);
  var added = 0, failed = 0;
  for (final t in tracks) {
    final url = t.watchUrl;
    if (url == null) continue;
    if (manager.isDownloading(url)) {
      added++;
      continue;
    }
    try {
      final info = await manager.resolver.resolve(url);
      final format = _pick(info.formats, kind);
      if (format == null) {
        failed++;
        continue;
      }
      await manager.add(info, format);
      added++;
    } catch (_) {
      failed++;
    }
  }
  if (!messenger.mounted) return;
  showToast(
    messenger,
    failed == 0 ? 'All $added songs added to Downloads' : '$added added · $failed could not be downloaded',
    icon: failed == 0 ? IconsaxPlusBroken.tick_circle : IconsaxPlusBroken.info_circle,
  );
}

MediaFormat? _pick(List<MediaFormat> formats, PlaylistDownload kind) {
  if (kind == PlaylistDownload.audio) {
    final audio = formats.where((f) => f.type == FormatType.audio).toList();
    return audio.where((f) => f.extension == 'm4a').firstOrNull ?? audio.firstOrNull;
  }
  final want = switch (kind) { PlaylistDownload.video1080 => 1080, PlaylistDownload.video720 => 720, _ => 360 };
  int height(MediaFormat f) => int.tryParse(RegExp(r'(\d{3,4})p').firstMatch(f.detail ?? '')?.group(1) ?? '') ?? 0;
  final video = formats.where((f) => f.type == FormatType.video && f.extension == 'mp4').toList()
    ..sort((a, b) => height(b).compareTo(height(a)));
  // The best quality at or under the one asked for; the smallest otherwise.
  return video.where((f) => height(f) <= want).firstOrNull ?? video.lastOrNull;
}
