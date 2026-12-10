import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/services.dart';
import 'package:iconsax_plus/iconsax_plus.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/format.dart';
import '../../models/download_item.dart';
import '../../models/file_kind.dart';
import '../../services/download_manager.dart';
import '../../services/music/music_player.dart';
import '../../services/music/track.dart';
import '../../services/music/youtube_music.dart';
import '../theme/neu_theme.dart';
import '../viewer/now_playing_screen.dart';
import '../widgets/common.dart';
import '../widgets/glass.dart';
import '../widgets/mini_player.dart';
import '../widgets/mobile_list.dart';
import '../widgets/neu.dart';
import '../widgets/song_download.dart';
import 'add_download_sheet.dart';
import 'playlist_screen.dart';

/// Music: search YouTube and stream songs, or play what you downloaded.
class MusicScreen extends StatefulWidget {
  const MusicScreen({super.key, required this.manager, required this.compact});

  final DownloadManager manager;
  final bool compact;

  @override
  State<MusicScreen> createState() => _MusicScreenState();
}

const _genres = ['Top hits', 'Afrobeats', 'Amapiano', 'Hip hop', 'R&B', 'Chill', 'Gospel', 'Workout'];
const _recentKey = 'music.recentSearches';

class _MusicScreenState extends State<MusicScreen> {
  final _yt = YouTubeMusic();
  final _query = TextEditingController();
  final _focus = FocusNode();
  final _scroll = ScrollController();
  final _prefs = SharedPreferencesAsync();

  String _searched = '';
  List<Track> _results = const [];
  List<PlaylistSummary> _playlists = const [];
  List<String> _suggestions = const [];
  List<String> _recent = const [];
  bool _loading = false;
  bool _loadingMore = false;
  bool _noMore = false;
  String? _error;
  Timer? _debounce;
  int _request = 0;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_maybeLoadMore);
    _focus.addListener(() => setState(() {}));
    _prefs.getStringList(_recentKey).then((v) {
      if (mounted && v != null) setState(() => _recent = v);
    }).catchError((_) {});
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _query.dispose();
    _focus.dispose();
    _scroll.dispose();
    _yt.close();
    super.dispose();
  }

  // ── Search ────────────────────────────────────────────────────────────

  void _onChanged(String text) {
    _debounce?.cancel();
    if (text.trim().isEmpty) {
      setState(() => _suggestions = const []);
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 250), () async {
      final s = await _yt.suggestions(text);
      if (mounted && _query.text == text) setState(() => _suggestions = s);
    });
  }

  Future<void> _search(String query) async {
    final q = query.trim();
    if (q.isEmpty) return;
    _focus.unfocus();
    // A pasted playlist link opens the playlist.
    final listId = YouTubeMusic.playlistIdIn(q);
    if (listId != null && !q.contains('watch?')) {
      setState(() => _suggestions = const []);
      openPlaylist(context, widget.manager, listId);
      return;
    }
    _query.text = q;
    final request = ++_request;
    setState(() {
      _searched = q;
      _loading = true;
      _error = null;
      _suggestions = const [];
      _noMore = false;
      _playlists = const [];
    });
    _remember(q);
    unawaited(_yt.searchPlaylists(q).then((p) {
      if (mounted && request == _request) setState(() => _playlists = p.take(12).toList());
    }));
    try {
      final results = await _yt.search(q);
      if (!mounted || request != _request) return;
      setState(() {
        _results = results;
        _loading = false;
        _noMore = results.isEmpty;
      });
      if (_scroll.hasClients) _scroll.jumpTo(0);
    } catch (e) {
      if (!mounted || request != _request) return;
      setState(() {
        _loading = false;
        _results = const [];
        _error = e.toString().contains('Socket') || e.toString().contains('Timeout')
            ? 'No connection. Check your internet and try again.'
            : 'YouTube search did not answer. Try again.';
      });
    }
  }

  Future<void> _maybeLoadMore() async {
    if (_loadingMore || _noMore || _loading || _results.isEmpty) return;
    if (_scroll.position.extentAfter > 600) return;
    setState(() => _loadingMore = true);
    final request = _request;
    try {
      final more = await _yt.more();
      if (!mounted || request != _request) return;
      final seen = _results.map((t) => t.id).toSet();
      setState(() {
        _results = [..._results, ...more.where((t) => seen.add(t.id))];
        _noMore = more.isEmpty;
      });
    } catch (_) {
      _noMore = true;
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  void _clear() {
    _query.clear();
    _request++;
    setState(() {
      _searched = '';
      _results = const [];
      _playlists = const [];
      _suggestions = const [];
      _error = null;
      _loading = false;
    });
  }

  void _remember(String q) {
    final list = [q, ..._recent.where((r) => r.toLowerCase() != q.toLowerCase())].take(8).toList();
    setState(() => _recent = list);
    _prefs.setStringList(_recentKey, list).catchError((_) {});
  }

  void _forgetRecent() {
    setState(() => _recent = const []);
    _prefs.remove(_recentKey).catchError((_) {});
  }

  // ── Playing ───────────────────────────────────────────────────────────

  List<Track> get _downloaded => [
        for (final i in widget.manager.completed)
          if (i.kind == FileKind.audio && i.filePath != null) Track.fromDownload(i),
      ];

  /// A tapped search result plays with YouTube's recommendations after it.
  Future<void> _playRadio(Track t) async {
    final p = Music.player;
    if (p == null) return;
    HapticFeedback.selectionClick();
    await p.playRadio(t);
  }

  Future<void> _play(List<Track> list, int index, {bool shuffle = false}) async {
    final p = Music.player;
    if (p == null) return;
    HapticFeedback.selectionClick();
    if (shuffle != p.shuffle) await p.toggleShuffle();
    await p.playTracks(list, start: index);
  }

  void _more(Track t) => showSongActions(context, widget.manager, t);

  void _openPlaylist(PlaylistSummary pl) => openPlaylist(context, widget.manager, pl.id, summary: pl);

  // ── Build ─────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final pad = widget.compact ? 20.0 : 36.0;
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 860),
        child: CustomScrollView(
          controller: _scroll,
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          slivers: [
            SliverPadding(
              padding: EdgeInsets.fromLTRB(pad, widget.compact ? 16 : 36, pad, 0),
              sliver: SliverToBoxAdapter(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  LargeTitle(
                    title: 'Discover',
                    subtitle: Text('Songs, playlists and lyrics from YouTube', style: TextStyle(color: context.neu.textTertiary)),
                  ),
                  const SizedBox(height: 14),
                  _searchField(),
                  _suggestionList(),
                ]),
              ),
            ),
            ..._body(pad),
            SliverToBoxAdapter(child: SizedBox(height: BottomInset.of(context))),
          ],
        ),
      ),
    );
  }

  Widget _searchField() {
    final neu = context.neu;
    return NeuTextField(
      controller: _query,
      focusNode: _focus,
      hint: 'Search songs, artists, playlists or paste a link',
      textInputAction: TextInputAction.search,
      prefix: Icon(IconsaxPlusBroken.search_normal_1, color: neu.textTertiary, size: 20),
      suffix: _query.text.isEmpty && _searched.isEmpty
          ? null
          : IconButton(
              tooltip: 'Clear',
              onPressed: _clear,
              icon: Icon(IconsaxPlusBroken.close_circle, color: neu.textTertiary, size: 20),
            ),
      onChanged: (t) {
        setState(() {});
        _onChanged(t);
      },
      onSubmitted: _search,
    );
  }

  Widget _suggestionList() {
    final show = _focus.hasFocus && _suggestions.isNotEmpty && _query.text.trim().isNotEmpty;
    final neu = context.neu;
    return AnimatedSize(
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOutCubic,
      child: !show
          ? const SizedBox(width: double.infinity)
          : Padding(
              padding: const EdgeInsets.only(top: 10),
              child: InsetGroup(children: [
                for (final s in _suggestions)
                  InkWell(
                    onTap: () => _search(s),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
                      child: Row(children: [
                        Icon(IconsaxPlusBroken.search_normal_1, size: 17, color: neu.textTertiary),
                        const SizedBox(width: 12),
                        Expanded(child: Text(s, maxLines: 1, overflow: TextOverflow.ellipsis)),
                        Icon(IconsaxPlusBroken.arrow_up_1, size: 16, color: neu.textTertiary),
                      ]),
                    ),
                  ),
              ]),
            ),
    );
  }

  List<Widget> _body(double pad) {
    final neu = context.neu;
    Widget boxed(Widget child) => SliverPadding(
          padding: EdgeInsets.fromLTRB(pad, 22, pad, 0),
          sliver: SliverToBoxAdapter(child: child),
        );

    if (Music.player == null) {
      return [boxed(const _Notice(icon: IconsaxPlusBroken.music, text: 'Music playback is not available on this device yet.'))];
    }

    if (_loading) {
      return [
        boxed(SectionLabel('Searching “$_searched”')),
        SliverPadding(
          padding: EdgeInsets.symmetric(horizontal: pad),
          sliver: SliverToBoxAdapter(child: InsetGroup(children: [for (var i = 0; i < 6; i++) const _SkeletonRow()])),
        ),
      ];
    }

    if (_error != null) {
      return [
        boxed(_Notice(
          icon: IconsaxPlusBroken.wifi_square,
          text: _error!,
          action: TextButton(onPressed: () => _search(_searched), child: Text('Try again', style: TextStyle(color: neu.accent))),
        )),
      ];
    }

    if (_searched.isNotEmpty) {
      if (_results.isEmpty) {
        return [boxed(_Notice(icon: IconsaxPlusBroken.music_filter, text: 'No songs found for “$_searched”.'))];
      }
      return [
        if (_playlists.isNotEmpty) ...[
          boxed(const SectionLabel('Playlists')),
          SliverToBoxAdapter(
            child: SizedBox(
              height: 214,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: EdgeInsets.symmetric(horizontal: pad),
                itemCount: _playlists.length,
                separatorBuilder: (_, _) => const SizedBox(width: 14),
                itemBuilder: (context, i) => PlaylistCard(playlist: _playlists[i], onTap: () => _openPlaylist(_playlists[i])),
              ),
            ),
          ),
        ],
        boxed(SectionLabel(
          'Songs',
          trailing: _PillButton(icon: IconsaxPlusBroken.play, label: 'Play all', onTap: () => _play(_results, 0)),
        )),
        SliverPadding(
          padding: EdgeInsets.symmetric(horizontal: pad),
          sliver: SliverToBoxAdapter(
            child: InsetGroup(children: [
              for (final t in _results)
                SongRow(track: t, onTap: () => _playRadio(t), onMore: () => _more(t)),
            ]),
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Center(
              child: _loadingMore
                  ? SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 2.2, color: neu.accent))
                  : _noMore
                      ? Text('That’s everything', style: TextStyle(color: neu.textTertiary, fontSize: 12.5))
                      : const SizedBox(height: 22),
            ),
          ),
        ),
      ];
    }

    // Home: quick searches and your music.
    final downloaded = _downloaded;
    return [
      boxed(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const SectionLabel('Explore'),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final g in _genres) _Chip(label: g, icon: IconsaxPlusBroken.music_square, onTap: () => _search(g == 'Top hits' ? 'top hits ${DateTime.now().year}' : '$g songs')),
        ]),
      ])),
      if (_recent.isNotEmpty)
        boxed(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SectionLabel('Recent searches',
              trailing: GestureDetector(
                onTap: _forgetRecent,
                child: Text('Clear', style: TextStyle(color: neu.accent, fontSize: 13, fontWeight: FontWeight.w600)),
              )),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final r in _recent) _Chip(label: r, icon: IconsaxPlusBroken.clock, onTap: () => _search(r)),
          ]),
        ])),
      boxed(SectionLabel(
        'Your music',
        trailing: downloaded.isEmpty
            ? null
            : Row(mainAxisSize: MainAxisSize.min, children: [
                _PillButton(icon: IconsaxPlusBroken.shuffle, label: 'Shuffle', onTap: () => _play(downloaded, 0, shuffle: true)),
                const SizedBox(width: 8),
                _PillButton(icon: IconsaxPlusBroken.play, label: 'Play', onTap: () => _play(downloaded, 0)),
              ]),
      )),
      SliverPadding(
        padding: EdgeInsets.symmetric(horizontal: pad),
        sliver: SliverToBoxAdapter(
          child: downloaded.isEmpty
              ? const _Notice(
                  icon: IconsaxPlusBroken.music_library_2,
                  text: 'Songs you download show up here. Search above, then tap ⋯ › Download to keep a song.',
                )
              : InsetGroup(children: [
                  for (final (i, t) in downloaded.indexed)
                    SongRow(track: t, onTap: () => _play(downloaded, i), onMore: () => _more(t)),
                ]),
        ),
      ),
    ];
  }
}

/// Play now / next / queue, download and copy link for one song.
void showSongActions(BuildContext context, DownloadManager manager, Track t) {
  final p = Music.player;
  showActionSheet(
    context,
    title: t.title,
    subtitle: t.artist,
    leading: TrackArt(track: t, size: 46),
    actions: [
      if (p != null) ...[
        SheetAction(IconsaxPlusBroken.play_circle, 'Play now', () => t.isYouTube ? p.playRadio(t) : p.playTracks([t])),
        SheetAction(IconsaxPlusBroken.next, 'Play next', () {
          p.playNext(t);
          showToast(context, 'Plays next', icon: IconsaxPlusBroken.music_playlist);
        }),
        SheetAction(IconsaxPlusBroken.music_playlist, 'Add to queue', () {
          p.enqueue(t);
          showToast(context, 'Added to queue', icon: IconsaxPlusBroken.music_playlist);
        }),
      ],
      if (t.watchUrl != null) ...[
        SheetAction(IconsaxPlusBroken.import_2, 'Download song', () => downloadSong(context, t)),
        SheetAction(IconsaxPlusBroken.video_square, 'Download video or other quality', () => showAddDownload(context, manager, url: t.watchUrl, preferAudio: true)),
        SheetAction(IconsaxPlusBroken.copy, 'Copy link', () {
          Clipboard.setData(ClipboardData(text: t.watchUrl!));
          showToast(context, 'Link copied', icon: IconsaxPlusBroken.tick_circle);
        }),
      ],
    ],
  );
}

/// One song: artwork, title, artist and length; a live level icon when it
/// is the one playing.
class SongRow extends StatelessWidget {
  const SongRow({super.key, required this.track, required this.onTap, required this.onMore});
  final Track track;
  final VoidCallback onTap;
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context) {
    final neu = context.neu;
    final theme = Theme.of(context);
    final p = Music.player;
    return Appear(
      child: InkWell(
        onTap: onTap,
        onLongPress: onMore,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 9, 4, 9),
          child: Row(children: [
            TrackArt(track: track, size: 50, radius: 11),
            const SizedBox(width: 13),
            Expanded(
              child: StreamBuilder<MediaItem?>(
                stream: p?.mediaItem,
                initialData: p?.mediaItem.value,
                builder: (context, snap) {
                  final playing = snap.data?.id == track.id;
                  return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      if (playing) ...[
                        Icon(IconsaxPlusBroken.sound, size: 15, color: neu.accent),
                        const SizedBox(width: 6),
                      ],
                      Expanded(
                        child: Text(track.title, maxLines: 1, overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w600, color: playing ? neu.accent : null)),
                      ),
                      SongDownloadBadge(track: track),
                    ]),
                    const SizedBox(height: 3),
                    Text(
                      [if ((track.artist ?? '').isNotEmpty) track.artist!, if (track.duration != null) formatDuration(track.duration!)].join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(color: neu.textTertiary),
                    ),
                  ]);
                },
              ),
            ),
            IconButton(
              tooltip: 'More',
              onPressed: onMore,
              icon: Icon(IconsaxPlusBroken.more, color: neu.textTertiary, size: 20),
            ),
          ]),
        ),
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.label, required this.icon, required this.onTap});
  final String label;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final neu = context.neu;
    return GestureDetector(
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: Glass.frosted(
        radius: 18,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 15, color: neu.accent),
          const SizedBox(width: 7),
          Text(label, style: TextStyle(color: neu.textPrimary, fontSize: 13, fontWeight: FontWeight.w500)),
        ]),
      ),
    );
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
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(color: neu.accent.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(14)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 14, color: neu.accent),
          const SizedBox(width: 5),
          Text(label, style: TextStyle(color: neu.accent, fontSize: 12.5, fontWeight: FontWeight.w600)),
        ]),
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({required this.icon, required this.text, this.action});
  final IconData icon;
  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final neu = context.neu;
    return Glass.frosted(
      padding: const EdgeInsets.all(18),
      child: Row(children: [
        IconBadge(icon: icon, color: neu.accent, size: 42),
        const SizedBox(width: 14),
        Expanded(child: Text(text, style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: neu.textSecondary))),
        ?action,
      ]),
    );
  }
}

class _SkeletonRow extends StatelessWidget {
  const _SkeletonRow();

  @override
  Widget build(BuildContext context) {
    final c = context.neu.textTertiary.withValues(alpha: 0.12);
    Widget bar(double w, double h) => Container(width: w, height: h, decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(6)));
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      child: Row(children: [
        Container(width: 50, height: 50, decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(11))),
        const SizedBox(width: 13),
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [bar(180, 12), const SizedBox(height: 8), bar(110, 10)]),
      ]),
    );
  }
}

/// Plays downloaded songs in the music player, starting at [item].
Future<bool> playDownloadedMusic(BuildContext context, DownloadManager manager, DownloadItem item) async {
  final p = Music.player;
  if (p == null) return false;
  final songs = [
    for (final i in manager.completed)
      if (i.kind == FileKind.audio && i.filePath != null) i,
  ];
  if (!songs.any((i) => i.id == item.id)) songs.insert(0, item);
  final tracks = [for (final i in songs) Track.fromDownload(i)];
  await p.playTracks(tracks, start: songs.indexWhere((i) => i.id == item.id));
  if (context.mounted) await openNowPlaying(context);
  return true;
}
