import 'package:audio_service/audio_service.dart';
import 'package:flutter/services.dart';
import 'package:iconsax_plus/iconsax_plus.dart';
import 'package:material_ui/material_ui.dart';

import '../../services/music/music_player.dart';
import '../../services/music/track.dart';
import '../theme/neu_theme.dart';
import '../viewer/now_playing_screen.dart';
import 'glass.dart';

/// Space pages leave at the bottom for the floating tab bar, plus the mini
/// player when music is on.
class BottomInset extends InheritedWidget {
  const BottomInset({super.key, required this.extra, required super.child});

  final double extra;

  static double of(BuildContext context) => 130 + (context.dependOnInheritedWidgetOfExactType<BottomInset>()?.extra ?? 0);

  @override
  bool updateShouldNotify(BottomInset old) => old.extra != extra;
}

/// Height the mini player takes, including its gap.
const kMiniPlayerSpace = 72.0;

/// Builds [builder] with whether a song is loaded, so layouts can make room.
class MusicActive extends StatelessWidget {
  const MusicActive({super.key, required this.builder});
  final Widget Function(BuildContext context, bool active) builder;

  @override
  Widget build(BuildContext context) {
    final p = Music.player;
    if (p == null) return builder(context, false);
    return StreamBuilder<MediaItem?>(stream: p.mediaItem, initialData: p.mediaItem.value, builder: (context, snap) => builder(context, snap.data != null));
  }
}

/// The song that is playing, floating above the tab bar. Tap (or swipe up)
/// for the full player; swipe sideways to stop.
class MiniPlayer extends StatelessWidget {
  const MiniPlayer({super.key});

  @override
  Widget build(BuildContext context) {
    final p = Music.player;
    if (p == null) return const SizedBox.shrink();
    return StreamBuilder<MediaItem?>(
      stream: p.mediaItem,
      initialData: p.mediaItem.value,
      builder: (context, snap) {
        final track = Track.fromMediaItem(snap.data);
        return AnimatedSwitcher(
          duration: const Duration(milliseconds: 320),
          switchInCurve: Curves.easeOutBack,
          transitionBuilder: (child, a) => SlideTransition(
            position: Tween(begin: const Offset(0, 0.4), end: Offset.zero).animate(a),
            child: FadeTransition(opacity: a, child: child),
          ),
          child: track == null ? const SizedBox.shrink() : _Bar(key: const ValueKey('mini'), player: p, track: track),
        );
      },
    );
  }
}

class _Bar extends StatelessWidget {
  const _Bar({super.key, required this.player, required this.track});
  final MusicHandler player;
  final Track track;

  @override
  Widget build(BuildContext context) {
    final neu = context.neu;
    final theme = Theme.of(context);
    return Dismissible(
      key: const ValueKey('mini-dismiss'),
      direction: DismissDirection.horizontal,
      onDismissed: (_) {
        HapticFeedback.mediumImpact();
        player.stop();
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => openNowPlaying(context),
        onVerticalDragEnd: (d) {
          if ((d.primaryVelocity ?? 0) < -300) openNowPlaying(context);
        },
        child: Glass(
          height: 62,
          radius: 22,
          padding: EdgeInsets.zero,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(22),
            child: Stack(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 8, 6, 8),
                  child: Row(
                    children: [
                      // The next song's cover and name slide in over the last one.
                      Hero(
                        tag: 'now-playing-art',
                        child: SizedBox.square(
                          dimension: 46,
                          child: AnimatedSwitcher(
                            duration: const Duration(milliseconds: 320),
                            transitionBuilder: (child, a) => FadeTransition(
                              opacity: a,
                              child: ScaleTransition(scale: Tween(begin: 0.8, end: 1.0).animate(a), child: child),
                            ),
                            child: TrackArt(key: ValueKey(track.id), track: track, size: 46, radius: 12),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: ClipRect(
                          child: AnimatedSwitcher(
                            duration: const Duration(milliseconds: 320),
                            layoutBuilder: (current, previous) => Stack(alignment: Alignment.centerLeft, children: [...previous, ?current]),
                            transitionBuilder: (child, a) => FadeTransition(
                              opacity: a,
                              child: SlideTransition(
                                position: Tween(begin: const Offset(0.15, 0), end: Offset.zero).animate(CurvedAnimation(parent: a, curve: Curves.easeOutCubic)),
                                child: child,
                              ),
                            ),
                            child: Column(
                              key: ValueKey(track.id),
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  track.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  track.artist ?? '',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodySmall?.copyWith(color: neu.textTertiary),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      StreamBuilder<PlaybackState>(
                        stream: player.playbackState,
                        initialData: player.playbackState.value,
                        builder: (context, snap) {
                          final s = snap.data!;
                          final busy = s.processingState == AudioProcessingState.loading || s.processingState == AudioProcessingState.buffering;
                          return SizedBox(
                            width: 44,
                            height: 44,
                            child: busy && s.playing
                                ? Padding(
                                    padding: const EdgeInsets.all(12),
                                    child: CircularProgressIndicator(strokeWidth: 2.2, color: neu.accent),
                                  )
                                : IconButton(
                                    tooltip: s.playing ? 'Pause' : 'Play',
                                    onPressed: () {
                                      HapticFeedback.lightImpact();
                                      player.toggle();
                                    },
                                    icon: AnimatedSwitcher(
                                      duration: const Duration(milliseconds: 160),
                                      child: Icon(s.playing ? Icons.pause_rounded : Icons.play_arrow_rounded, key: ValueKey(s.playing), size: 30, color: neu.textPrimary),
                                    ),
                                  ),
                          );
                        },
                      ),
                      IconButton(
                        tooltip: 'Next',
                        onPressed: () {
                          HapticFeedback.selectionClick();
                          player.skipToNext();
                        },
                        icon: Icon(Icons.skip_next_rounded, size: 28, color: neu.textSecondary),
                      ),
                    ],
                  ),
                ),
                // Progress along the bottom edge.
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: StreamBuilder<PlaybackState>(
                    stream: player.playbackState,
                    initialData: player.playbackState.value,
                    builder: (context, st) {
                      final loading = st.data!.processingState == AudioProcessingState.loading;
                      if (loading) {
                        return LinearProgressIndicator(minHeight: 2.5, color: neu.accent, backgroundColor: Colors.transparent);
                      }
                      return RepaintBoundary(
                        child: StreamBuilder<Duration>(
                          stream: player.position,
                          builder: (context, snap) {
                            final total = player.mediaItem.value?.duration ?? Duration.zero;
                            final f = total.inMilliseconds == 0 ? 0.0 : ((snap.data ?? Duration.zero).inMilliseconds / total.inMilliseconds).clamp(0.0, 1.0);
                            return Align(
                              alignment: Alignment.centerLeft,
                              child: FractionallySizedBox(
                                widthFactor: f,
                                child: Container(height: 2.5, color: neu.accent),
                              ),
                            );
                          },
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Song artwork with a soft fallback.
class TrackArt extends StatelessWidget {
  const TrackArt({super.key, required this.track, required this.size, this.radius = 12, this.large = false});
  final Track track;
  final double size;
  final double radius;

  /// Use the large cover (now playing) rather than the small thumbnail.
  final bool large;

  @override
  Widget build(BuildContext context) {
    final neu = context.neu;
    final fallback = Container(
      color: neu.accent.withValues(alpha: 0.14),
      alignment: Alignment.center,
      child: Icon(IconsaxPlusBroken.music, color: neu.accent, size: size * 0.42),
    );
    final small = track.thumb;
    final url = large ? track.cover : small;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    Widget image(String u, Widget onError) => Image.network(u, fit: BoxFit.cover, cacheWidth: (size * dpr).round(), gaplessPlayback: true, errorBuilder: (_, _, _) => onError);
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox.square(
        dimension: size,
        // Large covers fall back to the small one (not every video has one).
        child: url == null ? fallback : image(url, large && small != null && small != url ? image(small, fallback) : fallback),
      ),
    );
  }
}
