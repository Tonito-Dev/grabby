import 'dart:async';
import 'dart:ui' show ImageFilter;

import 'package:audio_service/audio_service.dart';
import 'package:flutter/services.dart';
import 'package:iconsax_plus/iconsax_plus.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../services/music/music_player.dart';
import '../../services/music/track.dart';
import '../widgets/common.dart';
import '../widgets/song_download.dart';
import 'lyrics_view.dart';
import '../widgets/mini_player.dart';
import 'player_widgets.dart';

/// Set by the app shell: starts a download for a link (the add sheet).
void Function(BuildContext context, String url)? downloadLink;

/// Opens the full player for the song that is playing.
Future<void> openNowPlaying(BuildContext context) {
  if (Music.player == null) return Future.value();
  return Navigator.of(context, rootNavigator: true).push(
    PageRouteBuilder<void>(
      transitionDuration: const Duration(milliseconds: 380),
      reverseTransitionDuration: const Duration(milliseconds: 280),
      pageBuilder: (_, _, _) => const NowPlayingScreen(),
      transitionsBuilder: (_, a, _, child) => SlideTransition(
        position: Tween(begin: const Offset(0, 1), end: Offset.zero).animate(CurvedAnimation(parent: a, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic)),
        child: child,
      ),
    ),
  );
}

class NowPlayingScreen extends StatefulWidget {
  const NowPlayingScreen({super.key});

  @override
  State<NowPlayingScreen> createState() => _NowPlayingScreenState();
}

class _NowPlayingScreenState extends State<NowPlayingScreen> {
  final MusicHandler _p = Music.player!;
  double _drag = 0; // Swipe-down-to-close distance.

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: StreamBuilder<MediaItem?>(
        stream: _p.mediaItem,
        initialData: _p.mediaItem.value,
        builder: (context, snap) {
          final track = Track.fromMediaItem(snap.data);
          if (track == null) {
            // Stopped (for example from the notification): close.
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) Navigator.of(context).maybePop();
            });
            return const ColoredBox(color: Color(0xFF0E1013));
          }
          return GestureDetector(
            onVerticalDragUpdate: (d) => setState(() => _drag = (_drag + d.delta.dy).clamp(0, 600)),
            onVerticalDragEnd: (d) {
              if (_drag > 140 || (d.primaryVelocity ?? 0) > 900) {
                Navigator.of(context).maybePop();
              } else {
                setState(() => _drag = 0);
              }
            },
            child: AnimatedContainer(
              duration: _drag == 0 ? const Duration(milliseconds: 220) : Duration.zero,
              curve: Curves.easeOutCubic,
              transform: Matrix4.translationValues(0, _drag, 0),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(_drag > 0 ? 28 : 0),
                child: Scaffold(
                  backgroundColor: const Color(0xFF0E1013),
                  body: Stack(
                    fit: StackFit.expand,
                    children: [
                      _Backdrop(track: track),
                      SafeArea(child: _content(track, accent)),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _content(Track track, Color accent) {
    return LayoutBuilder(
      builder: (context, box) {
        final art = [box.maxWidth - 56, box.maxHeight * 0.42, 420.0].reduce((a, b) => a < b ? a : b);
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Column(
            children: [
              const SizedBox(height: 6),
              Row(
                children: [
                  CircleButton(icon: IconsaxPlusBroken.arrow_down_1, tooltip: 'Close', onTap: () => Navigator.of(context).maybePop()),
                  Expanded(
                    child: Column(
                      children: [
                        const Text(
                          'NOW PLAYING',
                          style: TextStyle(color: Colors.white54, fontSize: 11, letterSpacing: 1.4, fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          !track.isYouTube || songLocalFile(track) != null ? (track.isYouTube ? 'Offline · downloaded' : 'Your music') : (_p.radioMode.value ? 'YouTube radio' : 'From YouTube'),
                          style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                  ),
                  CircleButton(icon: IconsaxPlusBroken.more, tooltip: 'More', onTap: () => _more(track)),
                ],
              ),
              const Spacer(),
              StreamBuilder<PlaybackState>(
                stream: _p.playbackState,
                initialData: _p.playbackState.value,
                builder: (context, snap) {
                  final st = snap.data!;
                  final loading = st.processingState == AudioProcessingState.loading || st.processingState == AudioProcessingState.buffering;
                  return AnimatedScale(
                    scale: st.playing || loading ? 1 : 0.86,
                    duration: const Duration(milliseconds: 450),
                    curve: Curves.easeOutBack,
                    child: Container(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(24),
                        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.45), blurRadius: 40, offset: const Offset(0, 18))],
                      ),
                      child: Hero(
                        tag: 'now-playing-art',
                        child: SizedBox.square(
                          dimension: art,
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              // A new song slides its cover in over the old one.
                              AnimatedSwitcher(
                                duration: const Duration(milliseconds: 420),
                                switchInCurve: Curves.easeOutCubic,
                                switchOutCurve: Curves.easeInCubic,
                                transitionBuilder: (child, a) => FadeTransition(
                                  opacity: a,
                                  child: ScaleTransition(scale: Tween(begin: 0.92, end: 1.0).animate(a), child: child),
                                ),
                                child: TrackArt(key: ValueKey(track.id), track: track, size: art, radius: 24, large: true),
                              ),
                              Positioned(
                                left: 0,
                                right: 0,
                                bottom: 14,
                                child: Center(
                                  child: AnimatedOpacity(
                                    opacity: loading ? 1 : 0,
                                    duration: const Duration(milliseconds: 250),
                                    child: const Frost(
                                      padding: EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          SizedBox.square(dimension: 13, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)),
                                          SizedBox(width: 8),
                                          Text(
                                            'Loading',
                                            style: TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w600),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
              const Spacer(),
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 360),
                      layoutBuilder: (current, previous) => Stack(alignment: Alignment.centerLeft, children: [...previous, ?current]),
                      transitionBuilder: (child, a) => FadeTransition(
                        opacity: a,
                        child: SlideTransition(
                          position: Tween(begin: const Offset(0, 0.25), end: Offset.zero).animate(CurvedAnimation(parent: a, curve: Curves.easeOutCubic)),
                          child: child,
                        ),
                      ),
                      child: Column(
                        key: ValueKey(track.id),
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            track.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w700, height: 1.2),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            track.artist ?? '',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Colors.white60, fontSize: 15),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (track.isYouTube) SongDownloadButton(track: track, size: 46),
                ],
              ),
              const SizedBox(height: 18),
              _Timeline(player: _p, accent: accent),
              const SizedBox(height: 10),
              _transport(),
              const SizedBox(height: 18),
              _footer(),
              const SizedBox(height: 10),
            ],
          ),
        );
      },
    );
  }

  Widget _transport() {
    return StreamBuilder<PlaybackState>(
      stream: _p.playbackState,
      initialData: _p.playbackState.value,
      builder: (context, snap) {
        final s = snap.data!;
        final accent = Theme.of(context).colorScheme.primary;
        final busy = s.playing && (s.processingState == AudioProcessingState.loading || s.processingState == AudioProcessingState.buffering);
        final repeatIcon = s.repeatMode == AudioServiceRepeatMode.one ? IconsaxPlusBroken.repeate_one : IconsaxPlusBroken.repeat;
        return Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            _Toggle(icon: IconsaxPlusBroken.shuffle, active: s.shuffleMode != AudioServiceShuffleMode.none, accent: accent, tooltip: 'Shuffle', onTap: _p.toggleShuffle),
            CircleButton(icon: Icons.skip_previous_rounded, size: 54, tooltip: 'Previous', onTap: _p.skipToPrevious),
            PlayButton(playing: s.playing, buffering: busy, onTap: _p.toggle),
            CircleButton(icon: Icons.skip_next_rounded, size: 54, tooltip: 'Next', onTap: _p.skipToNext),
            _Toggle(
              icon: repeatIcon,
              active: s.repeatMode != AudioServiceRepeatMode.none,
              accent: accent,
              tooltip: switch (s.repeatMode) {
                AudioServiceRepeatMode.one => 'Repeating this song',
                AudioServiceRepeatMode.all => 'Repeating all',
                _ => 'Repeat',
              },
              onTap: _p.cycleRepeat,
            ),
          ],
        );
      },
    );
  }

  Widget _footer() {
    return Row(
      children: [
        ValueListenableBuilder<DateTime?>(
          valueListenable: _p.sleepAt,
          builder: (context, at, _) => _FooterChip(
            icon: IconsaxPlusBroken.moon,
            label: at != null ? _SleepLeft(at: at) : Text(_p.sleepsAtEndOfSong ? 'End of song' : 'Sleep'),
            active: at != null || _p.sleepsAtEndOfSong,
            onTap: _sleepTimer,
          ),
        ),
        const Spacer(),
        _FooterChip(icon: IconsaxPlusBroken.document_text, label: const Text('Lyrics'), onTap: () => showLyrics(context, _p)),
        const Spacer(),
        StreamBuilder<List<MediaItem>>(
          stream: _p.queue,
          initialData: _p.queue.value,
          builder: (context, snap) => _FooterChip(icon: IconsaxPlusBroken.music_playlist, label: Text('Queue · ${snap.data?.length ?? 0}'), onTap: _showQueue),
        ),
      ],
    );
  }

  void _download(Track track) {
    final url = track.watchUrl;
    if (url == null || downloadLink == null) return;
    Navigator.of(context).maybePop();
    downloadLink!(context, url);
  }

  void _more(Track track) {
    showActionSheet(
      context,
      title: track.title,
      subtitle: track.artist,
      actions: [
        if (track.isYouTube) ...[
          SheetAction(IconsaxPlusBroken.import_2, 'Download song', () => downloadSong(context, track)),
          if (downloadLink != null) SheetAction(IconsaxPlusBroken.video_square, 'Download video or other quality', () => _download(track)),
        ],
        SheetAction(IconsaxPlusBroken.document_text, 'Lyrics', () => showLyrics(context, _p)),
        SheetAction(IconsaxPlusBroken.moon, 'Sleep timer', _sleepTimer),
        SheetAction(IconsaxPlusBroken.timer_1, 'Playback speed', _speed),
        if (track.watchUrl != null)
          SheetAction(IconsaxPlusBroken.copy, 'Copy link', () {
            Clipboard.setData(ClipboardData(text: track.watchUrl!));
            showToast(context, 'Link copied', icon: IconsaxPlusBroken.tick_circle);
          }),
        SheetAction(IconsaxPlusBroken.stop_circle, 'Stop and close player', () {
          _p.stop();
        }, destructive: true),
      ],
    );
  }

  Future<void> _speed() async {
    final picked = await showModalBottomSheet<double>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (context) => SpeedSheet(current: _p.playbackState.value.speed),
    );
    if (picked != null) await _p.setSpeed(picked);
  }

  void _sleepTimer() {
    void set(Duration? d, String message) {
      _p.setSleepTimer(d);
      setState(() {});
      showToast(context, message, icon: IconsaxPlusBroken.moon);
    }

    showActionSheet(
      context,
      title: 'Sleep timer',
      subtitle: 'Music pauses by itself',
      actions: [
        for (final m in const [15, 30, 45, 60]) SheetAction(IconsaxPlusBroken.timer_1, '$m minutes', () => set(Duration(minutes: m), 'Music stops in $m minutes')),
        SheetAction(IconsaxPlusBroken.music, 'End of this song', () => set(Duration.zero, 'Music stops after this song')),
        if (_p.sleepAt.value != null || _p.sleepsAtEndOfSong) SheetAction(IconsaxPlusBroken.close_circle, 'Turn off', () => set(null, 'Sleep timer off'), destructive: true),
      ],
    );
  }

  void _showQueue() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (context) => _QueueSheet(player: _p),
    );
  }
}

/// The cover, blurred and darkened, behind everything.
/// Seek bar and times. Its own widget: it updates many times a second and
/// while dragging, and the rest of the screen should not rebuild with it.
class _Timeline extends StatefulWidget {
  const _Timeline({required this.player, required this.accent});
  final MusicHandler player;
  final Color accent;

  @override
  State<_Timeline> createState() => _TimelineState();
}

class _TimelineState extends State<_Timeline> {
  Duration? _scrub;
  bool _remaining = false;

  @override
  Widget build(BuildContext context) {
    final accent = widget.accent;
    return RepaintBoundary(
      child: StreamBuilder<Duration>(
        stream: widget.player.position,
        builder: (context, snap) {
          final total = widget.player.mediaItem.value?.duration ?? Duration.zero;
          final pos = _scrub ?? snap.data ?? Duration.zero;
          final buffered = widget.player.playbackState.value.bufferedPosition;
          return Column(
            children: [
              Scrubber(
                position: pos,
                duration: total,
                buffered: buffered,
                accent: accent,
                onStart: () => setState(() => _scrub = pos),
                onChanged: (d) => setState(() => _scrub = d),
                onEnd: () {
                  final to = _scrub;
                  if (to != null) widget.player.seek(to);
                  setState(() => _scrub = null);
                },
              ),
              Row(
                children: [
                  Text(formatDuration(pos), style: kTimeStyle),
                  const Spacer(),
                  GestureDetector(
                    onTap: () => setState(() => _remaining = !_remaining),
                    child: Text(total == Duration.zero ? '--:--' : (_remaining ? '−${formatDuration(total - pos)}' : formatDuration(total)), style: kTimeStyle),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

class _Backdrop extends StatelessWidget {
  const _Backdrop({required this.track});
  final Track track;

  @override
  Widget build(BuildContext context) {
    final url = track.thumb ?? track.artwork;
    return RepaintBoundary(
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (url != null)
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 600),
              layoutBuilder: (current, previous) => Stack(fit: StackFit.expand, children: [...previous, ?current]),
              child: ImageFiltered(
                key: ValueKey(url),
                imageFilter: ImageFilter.blur(sigmaX: 60, sigmaY: 60, tileMode: TileMode.clamp),
                child: Image.network(url, fit: BoxFit.cover, cacheWidth: 200, errorBuilder: (_, _, _) => const SizedBox.shrink()),
              ),
            ),
          Container(color: Colors.black.withValues(alpha: 0.55)),
        ],
      ),
    );
  }
}

class _Toggle extends StatelessWidget {
  const _Toggle({required this.icon, required this.active, required this.accent, required this.tooltip, required this.onTap});
  final IconData icon;
  final bool active;
  final Color accent;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: tooltip,
    child: Pressable(
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: SizedBox(
        width: 44,
        height: 44,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: active ? accent : Colors.white70, size: 24),
            const SizedBox(height: 4),
            AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              width: active ? 4 : 0,
              height: 4,
              decoration: BoxDecoration(color: accent, shape: BoxShape.circle),
            ),
          ],
        ),
      ),
    ),
  );
}

class _FooterChip extends StatelessWidget {
  const _FooterChip({required this.icon, required this.label, required this.onTap, this.active = false});
  final IconData icon;
  final Widget label;
  final VoidCallback onTap;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    final color = active ? accent : Colors.white;
    return Pressable(
      onTap: onTap,
      child: Frost(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: color, size: 17),
            const SizedBox(width: 7),
            DefaultTextStyle(
              style: TextStyle(color: color, fontSize: 13, fontWeight: FontWeight.w600),
              child: label,
            ),
          ],
        ),
      ),
    );
  }
}

/// "12:34 left", ticking down.
class _SleepLeft extends StatefulWidget {
  const _SleepLeft({required this.at});
  final DateTime at;

  @override
  State<_SleepLeft> createState() => _SleepLeftState();
}

class _SleepLeftState extends State<_SleepLeft> {
  late final Timer _t = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));

  @override
  void dispose() {
    _t.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final left = widget.at.difference(DateTime.now());
    return Text('${formatDuration(left.isNegative ? Duration.zero : left)} left');
  }
}

class _QueueSheet extends StatelessWidget {
  const _QueueSheet({required this.player});
  final MusicHandler player;

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    final h = MediaQuery.sizeOf(context).height;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Frost(
          radius: 28,
          padding: const EdgeInsets.fromLTRB(8, 14, 8, 8),
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: h * 0.7),
            child: StreamBuilder<List<MediaItem>>(
              stream: player.queue,
              initialData: player.queue.value,
              builder: (context, snap) {
                final items = snap.data ?? const [];
                final current = player.index;
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Up next · ${items.length} songs',
                            style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w700),
                          ),
                          if (player.radioMode.value)
                            const Padding(
                              padding: EdgeInsets.only(top: 2),
                              child: Text('Picked by YouTube to follow this song · more load as you listen', style: TextStyle(color: Colors.white54, fontSize: 12)),
                            ),
                        ],
                      ),
                    ),
                    Flexible(
                      child: ListView.builder(
                        shrinkWrap: true,
                        itemCount: items.length,
                        itemBuilder: (context, i) {
                          final t = Track.fromMediaItem(items[i]);
                          if (t == null) return const SizedBox.shrink();
                          final playing = i == current;
                          final row = ListTile(
                            onTap: () {
                              HapticFeedback.selectionClick();
                              player.skipToQueueItem(i);
                            },
                            contentPadding: const EdgeInsets.symmetric(horizontal: 10),
                            leading: TrackArt(track: t, size: 44, radius: 10),
                            title: Text(
                              t.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(color: playing ? accent : Colors.white, fontWeight: FontWeight.w600, fontSize: 14),
                            ),
                            subtitle: Text(
                              t.artist ?? '',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(color: Colors.white54, fontSize: 12.5),
                            ),
                            trailing: playing
                                ? Icon(IconsaxPlusBroken.sound, color: accent, size: 20)
                                : Text(t.duration == null ? '' : formatDuration(t.duration!), style: const TextStyle(color: Colors.white38, fontSize: 12)),
                          );
                          if (playing) return row;
                          return Dismissible(
                            key: ValueKey(t.id),
                            direction: DismissDirection.endToStart,
                            background: Container(
                              alignment: Alignment.centerRight,
                              padding: const EdgeInsets.only(right: 20),
                              child: const Icon(IconsaxPlusBroken.trash, color: Colors.white70),
                            ),
                            onDismissed: (_) => player.removeQueueItemAt(i),
                            child: row,
                          );
                        },
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
