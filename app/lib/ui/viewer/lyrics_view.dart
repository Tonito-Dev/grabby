import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'dart:ui' show ImageFilter;

import 'package:audio_service/audio_service.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:iconsax_plus/iconsax_plus.dart';
import 'package:material_ui/material_ui.dart';

import '../../services/music/lyrics.dart';
import '../../services/music/music_player.dart';
import '../../services/music/track.dart';
import '../widgets/common.dart';
import '../widgets/mini_player.dart' show TrackArt;
import 'lyric_card.dart';
import 'player_widgets.dart';

const _files = MethodChannel('grabby/files');

/// Opens full-screen lyrics for whatever is playing.
Future<void> showLyrics(BuildContext context, MusicHandler player) {
  return Navigator.of(context).push(PageRouteBuilder<void>(
    opaque: false,
    transitionDuration: const Duration(milliseconds: 320),
    reverseTransitionDuration: const Duration(milliseconds: 260),
    pageBuilder: (_, _, _) => LyricsScreen(player: player),
    transitionsBuilder: (_, a, _, child) => FadeTransition(
      opacity: CurvedAnimation(parent: a, curve: Curves.easeOut),
      child: SlideTransition(
        position: Tween(begin: const Offset(0, 0.04), end: Offset.zero)
            .animate(CurvedAnimation(parent: a, curve: Curves.easeOutCubic)),
        child: child,
      ),
    ),
  ));
}

/// Lyrics that flow with the song, in the style of Apple Music:
/// * the line being sung is bright and fills from left to right as it plays;
///   lines around it are dimmed and softly blurred by distance;
/// * the view glides to keep the current line in place, and pauses following
///   while you scroll by hand;
/// * tap a line to jump there; long-press to select lines, which highlights
///   them, then copy or share.
class LyricsScreen extends StatefulWidget {
  const LyricsScreen({super.key, required this.player});
  final MusicHandler player;

  @override
  State<LyricsScreen> createState() => _LyricsScreenState();
}

class _LyricsScreenState extends State<LyricsScreen> with SingleTickerProviderStateMixin {
  final _scroll = ScrollController();
  final _keys = <int, GlobalKey>{};
  late final StreamSubscription<MediaItem?> _itemSub;
  late final StreamSubscription<Duration> _posSub;
  late final Ticker _ticker;

  Track? _track;
  Lyrics? _lyrics;
  bool _loading = true;
  int _line = -1;

  // Smooth position between the player's updates, for the fill sweep.
  Duration _reported = Duration.zero;
  final _since = Stopwatch();
  final _now = ValueNotifier<Duration>(Duration.zero);

  bool _follow = true;
  bool _userScrolling = false;
  Timer? _resumeFollow;

  final Set<int> _selected = {};
  bool get _selecting => _selected.isNotEmpty;

  MusicHandler get _p => widget.player;

  @override
  void initState() {
    super.initState();
    _reported = _p.currentPosition;
    _now.value = _reported;
    _since.start();
    _itemSub = _p.mediaItem.listen((_) => _load());
    _posSub = _p.position.listen((pos) {
      _reported = pos;
      _since
        ..reset()
        ..start();
    });
    _ticker = createTicker(_tick)..start();
  }

  @override
  void dispose() {
    _itemSub.cancel();
    _posSub.cancel();
    _ticker.dispose();
    _resumeFollow?.cancel();
    _scroll.dispose();
    _now.dispose();
    super.dispose();
  }

  void _tick(Duration _) {
    final playing = _p.playbackState.value.playing;
    final speed = _p.playbackState.value.speed;
    final pos = playing ? _reported + _since.elapsed * speed : _reported;
    _now.value = pos;
    final l = _lyrics;
    if (l == null || !l.hasSynced) return;
    final i = l.lineAt(pos + const Duration(milliseconds: 150));
    if (i != _line) {
      setState(() => _line = i);
      if (_follow && !_selecting) _center(i);
    }
  }

  Future<void> _load() async {
    final t = _p.current;
    if (t == null || t == _track) return;
    setState(() {
      _track = t;
      _lyrics = null;
      _loading = true;
      _line = -1;
      _keys.clear();
      _selected.clear();
    });
    final l = await LyricsService.forTrack(t);
    if (!mounted || _track != t) return;
    setState(() {
      _lyrics = l;
      _loading = false;
      _line = l != null && l.hasSynced ? l.lineAt(_now.value + const Duration(milliseconds: 150)) : -1;
    });
    // Open at the line being sung, not at the top.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final ctx = _line >= 0 ? _keys[_line]?.currentContext : null;
      if (ctx != null) {
        Scrollable.ensureVisible(ctx, alignment: 0.3);
      } else if (_scroll.hasClients) {
        _scroll.jumpTo(0);
      }
    });
  }

  void _center(int i) {
    if (i < 0) {
      if (_scroll.hasClients) _scroll.animateTo(0, duration: const Duration(milliseconds: 500), curve: Curves.easeOutCubic);
      return;
    }
    final ctx = _keys[i]?.currentContext;
    if (ctx == null) return;
    Scrollable.ensureVisible(ctx, alignment: 0.3, duration: const Duration(milliseconds: 650), curve: Curves.easeOutCubic);
  }

  bool _onScroll(ScrollNotification n) {
    if (n is UserScrollNotification) {
      final active = n.direction != ScrollDirection.idle;
      if (active != _userScrolling) setState(() => _userScrolling = active);
      if (active) {
        _follow = false;
        _resumeFollow?.cancel();
      } else {
        _resumeFollow = Timer(const Duration(seconds: 3), () {
          if (!mounted) return;
          _follow = true;
          _center(_line);
        });
      }
    }
    return false;
  }

  // ── Selecting, copying, sharing ───────────────────────────────────────

  String _selectedText() {
    final lines = _lyrics!.synced;
    final picked = (_selected.toList()..sort()).map((i) => lines[i].text).where((t) => t.isNotEmpty);
    return '${picked.join('\n')}\n\n— ${_credit()}';
  }

  String _allText() {
    final l = _lyrics!;
    final body = l.hasSynced ? l.synced.map((e) => e.text).join('\n').replaceAll(RegExp(r'\n{3,}'), '\n\n') : (l.plain ?? '');
    return '${body.trim()}\n\n— ${_credit()}';
  }

  String _credit() => [_track?.title, _track?.artist].whereType<String>().join(', ');

  Future<void> _copy(String text, String message) async {
    await Clipboard.setData(ClipboardData(text: text));
    HapticFeedback.lightImpact();
    if (!mounted) return;
    setState(_selected.clear);
    showToast(context, message, icon: IconsaxPlusBroken.copy_success);
  }

  Future<void> _share(String text) async {
    var ok = false;
    try {
      ok = await _files.invokeMethod<bool>('shareText', {'text': text}) ?? false;
    } catch (_) {}
    if (!ok) return _copy(text, 'Copied, ready to paste');
    if (mounted) setState(_selected.clear);
  }

  /// The selected lines as an image card (for a WhatsApp status or chat).
  void _shareCard() {
    final t = _track;
    if (t == null) return;
    final picked = _selected.toList()..sort();
    final lines = picked.map((i) => _lyrics!.synced[i].text).where((x) => x.isNotEmpty).toList();
    if (lines.isEmpty) return;
    setState(_selected.clear);
    final n = _nearby(picked.first, picked.last);
    showLyricCard(context, t, lines, before: n.$1, after: n.$2, clip: LyricClip(_lyrics!.synced, picked.first, picked.last));
  }

  /// Up to two sung lines just before [first] and just after [last].
  (List<String>, List<String>) _nearby(int first, int last) {
    final all = _lyrics!.synced;
    final before = <String>[];
    for (var i = first - 1; i >= 0 && before.length < 2; i--) {
      if (all[i].text.trim().isNotEmpty) before.insert(0, all[i].text);
    }
    final after = <String>[];
    for (var i = last + 1; i < all.length && after.length < 2; i++) {
      if (all[i].text.trim().isNotEmpty) after.add(all[i].text);
    }
    return (before, after);
  }

  void _toggle(int i) {
    HapticFeedback.selectionClick();
    setState(() => _selected.contains(i) ? _selected.remove(i) : _selected.add(i));
  }

  // ── Layout ────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final t = _track;
    return PopScope(
      canPop: !_selecting,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) setState(_selected.clear);
      },
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light,
        child: Scaffold(
          backgroundColor: const Color(0xFF0E1013),
          body: Stack(fit: StackFit.expand, children: [
            if (t != null) _Backdrop(track: t),
            SafeArea(
              child: Column(children: [
                _header(t),
                Expanded(child: _body()),
                if (_lyrics?.source != null && !_selecting)
                  Padding(
                    padding: const EdgeInsets.only(top: 2, bottom: 2),
                    child: Text('Lyrics from ${_lyrics!.source}', style: const TextStyle(color: Colors.white38, fontSize: 11)),
                  ),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 220),
                  child: _selecting ? _selectionBar() : _transport(),
                ),
              ]),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _header(Track? t) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 10, 12, 6),
      child: Row(children: [
        if (t != null) TrackArt(track: t, size: 46, radius: 10),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(t?.title ?? 'Lyrics', maxLines: 1, overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w700)),
            if (t?.artist != null)
              Text(t!.artist!, maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white60, fontSize: 13)),
          ]),
        ),
        if (_lyrics != null)
          CircleButton(icon: IconsaxPlusBroken.more, size: 38, tooltip: 'More', onTap: _more),
        const SizedBox(width: 6),
        CircleButton(icon: IconsaxPlusBroken.arrow_down_1, size: 38, tooltip: 'Close', onTap: () => Navigator.of(context).maybePop()),
      ]),
    );
  }

  void _more() {
    showActionSheet(context, title: 'Lyrics', subtitle: _credit(), actions: [
      if (_lyrics!.hasSynced)
        SheetAction(IconsaxPlusBroken.edit_2, 'Select lines', () {
          setState(() => _selected.add(math.max(_line, 0)));
        }),
      if (_lyrics!.hasSynced && _line >= 0 && _track != null)
        SheetAction(IconsaxPlusBroken.gallery_export, 'Share this line (image or video)', () {
          final text = _lyrics!.synced[_line].text;
          if (text.trim().isEmpty) return;
          final n = _nearby(_line, _line);
          showLyricCard(context, _track!, [text], before: n.$1, after: n.$2, clip: LyricClip(_lyrics!.synced, _line, _line));
        }),
      SheetAction(IconsaxPlusBroken.copy, 'Copy all lyrics', () => _copy(_allText(), 'Lyrics copied')),
      SheetAction(IconsaxPlusBroken.export_3, 'Share lyrics', () => _share(_allText())),
    ]);
  }

  Widget _body() {
    if (_loading) {
      return const Center(
        child: SizedBox(width: 28, height: 28, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white70)),
      );
    }
    final l = _lyrics;
    if (l == null || (!l.hasSynced && (l.plain ?? '').isEmpty)) {
      final instrumental = l?.instrumental == true;
      return Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(instrumental ? IconsaxPlusBroken.music : IconsaxPlusBroken.document_text, color: Colors.white38, size: 44),
          const SizedBox(height: 14),
          Text(instrumental ? 'This one is instrumental' : 'No lyrics found for this song',
              style: const TextStyle(color: Colors.white70, fontSize: 16, fontWeight: FontWeight.w600)),
        ]),
      );
    }
    final fade = ShaderMask(
      shaderCallback: (r) => const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Colors.transparent, Colors.white, Colors.white, Colors.transparent],
        stops: [0, 0.07, 0.86, 1],
      ).createShader(r),
      blendMode: BlendMode.dstIn,
      child: l.hasSynced ? _synced(l) : _plain(l),
    );
    return NotificationListener<ScrollNotification>(onNotification: _onScroll, child: fade);
  }

  /// Unsynced lyrics: free text selection with the system copy menu.
  Widget _plain(Lyrics l) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(26, 28, 26, 80),
      child: SelectableText(
        l.plain!,
        style: const TextStyle(color: Colors.white, fontSize: 24, height: 1.45, fontWeight: FontWeight.w800),
      ),
    );
  }

  Widget _synced(Lyrics l) {
    final h = MediaQuery.sizeOf(context).height;
    return SingleChildScrollView(
      controller: _scroll,
      padding: EdgeInsets.fromLTRB(14, h * 0.12, 14, h * 0.5),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (var i = 0; i < l.synced.length; i++) _lineWidget(l, i),
      ]),
    );
  }

  Widget _lineWidget(Lyrics l, int i) {
    final line = l.synced[i];
    final accent = Theme.of(context).colorScheme.primary;
    final current = i == _line;
    final selected = _selected.contains(i);
    final distance = (i - _line).abs();
    // Apple-style depth: lines away from the current one blur and dim, but
    // everything is sharp while you scroll or pick lines.
    final sharp = _userScrolling || _selecting || _line < 0;
    // Only the lines near the current one (the ones on screen) get a blur
    // layer; blurring every line of a song was the screen's biggest cost.
    final blur = sharp || current || distance > 5 ? 0.0 : math.min(distance, 4) * 0.7;
    final opacity = current ? 1.0 : (sharp ? 0.55 : math.max(0.18, 0.5 - distance * 0.06));
    final next = i + 1 < l.synced.length ? l.synced[i + 1].at : line.at + const Duration(seconds: 4);

    Widget text = line.text.isEmpty
        ? _Breath(active: current)
        : current
            // Repaints every frame: keep that to this one line.
            ? RepaintBoundary(child: ValueListenableBuilder<Duration>(
                valueListenable: _now,
                builder: (_, now, _) {
                  final span = (next - line.at).inMilliseconds;
                  final p = span <= 0 ? 1.0 : ((now - line.at).inMilliseconds / span).clamp(0.0, 1.0);
                  return _SweepText(text: line.text, progress: p);
                },
              ))
            : Text(line.text, style: _lineStyle);

    return Padding(
      key: _keys.putIfAbsent(i, GlobalKey.new),
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          if (_selecting) return _toggle(i);
          if (line.text.isEmpty) return;
          HapticFeedback.selectionClick();
          _p.seek(line.at);
          _follow = true;
          _center(i);
        },
        onLongPress: line.text.isEmpty ? null : () => _toggle(i),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: BoxDecoration(
            color: selected ? accent.withValues(alpha: 0.28) : Colors.transparent,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: selected ? accent.withValues(alpha: 0.7) : Colors.transparent, width: 1.2),
          ),
          child: AnimatedScale(
            scale: current ? 1.0 : 0.94,
            alignment: Alignment.centerLeft,
            duration: const Duration(milliseconds: 420),
            curve: Curves.easeOutCubic,
            child: AnimatedOpacity(
              opacity: selected ? 1.0 : opacity,
              duration: const Duration(milliseconds: 380),
              child: TweenAnimationBuilder<double>(
                tween: Tween(end: selected ? 0 : blur),
                duration: const Duration(milliseconds: 380),
                builder: (_, b, child) => b < 0.05
                    ? child!
                    : ImageFiltered(imageFilter: ImageFilter.blur(sigmaX: b, sigmaY: b), child: child),
                child: text,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _transport() {
    return StreamBuilder<PlaybackState>(
      key: const ValueKey('transport'),
      stream: _p.playbackState,
      initialData: _p.playbackState.value,
      builder: (context, snap) {
        final s = snap.data!;
        final buffering = s.processingState == AudioProcessingState.loading || s.processingState == AudioProcessingState.buffering;
        return Padding(
          padding: const EdgeInsets.fromLTRB(24, 4, 24, 14),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            CircleButton(icon: IconsaxPlusBold.previous, size: 50, tooltip: 'Previous', onTap: _p.skipToPrevious),
            const SizedBox(width: 26),
            SizedBox(
              width: 70,
              height: 70,
              child: PlayButton(playing: s.playing, buffering: buffering, onTap: _p.toggle),
            ),
            const SizedBox(width: 26),
            CircleButton(icon: IconsaxPlusBold.next, size: 50, tooltip: 'Next', onTap: _p.skipToNext),
          ]),
        );
      },
    );
  }

  Widget _selectionBar() {
    final accent = Theme.of(context).colorScheme.primary;
    return Padding(
      key: const ValueKey('select'),
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
      child: Frost(
        radius: 22,
        padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
        child: Row(children: [
          Expanded(
            child: Text('${_selected.length} ${_selected.length == 1 ? 'line' : 'lines'} selected',
                style: const TextStyle(color: Colors.white, fontSize: 14.5, fontWeight: FontWeight.w700)),
          ),
          _BarButton(icon: IconsaxPlusBroken.copy, label: 'Copy', color: accent, onTap: () => _copy(_selectedText(), 'Lines copied')),
          _BarButton(icon: IconsaxPlusBroken.gallery_export, label: 'Share', color: Colors.white, onTap: _shareCard),
          _BarButton(icon: IconsaxPlusBroken.close_circle, label: 'Done', color: Colors.white70, onTap: () => setState(_selected.clear)),
        ]),
      ),
    );
  }
}

const _lineStyle = TextStyle(color: Colors.white, fontSize: 30, height: 1.22, fontWeight: FontWeight.w800, letterSpacing: -0.4);

/// The current line, lit from left to right as it is sung. A line that
/// wraps fills one row after the other, the way it is sung, not all rows at
/// once.
class _SweepText extends StatelessWidget {
  const _SweepText({required this.text, required this.progress});
  final String text;
  final double progress;

  static final _bright = _lineStyle.copyWith(shadows: const [Shadow(color: Color(0x55FFFFFF), blurRadius: 14)]);
  static final _dim = _lineStyle.copyWith(color: const Color(0x66FFFFFF));

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, box) {
      final dir = Directionality.of(context);
      final scale = MediaQuery.textScalerOf(context);
      // Same font as the other lines (a bare TextPainter would use the
      // platform's default font).
      final base = DefaultTextStyle.of(context).style;
      TextPainter painter(TextStyle style) =>
          TextPainter(text: TextSpan(text: text, style: base.merge(style)), textDirection: dir, textScaler: scale)..layout(maxWidth: box.maxWidth);
      final bright = painter(_bright);
      final dim = painter(_dim);
      return CustomPaint(
        size: Size(box.maxWidth, bright.height),
        painter: _SweepPainter(bright: bright, dim: dim, progress: progress),
      );
    });
  }
}

class _SweepPainter extends CustomPainter {
  _SweepPainter({required this.bright, required this.dim, required this.progress});
  final TextPainter bright;
  final TextPainter dim;
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    dim.paint(canvas, Offset.zero);
    final rows = bright.computeLineMetrics();
    if (rows.isEmpty) return;
    // Share the progress across the rows by their width, so the sweep
    // moves at the same pace through every row.
    final total = rows.fold<double>(0, (a, r) => a + r.width);
    var lit = total * progress;
    const feather = 26.0;
    for (final r in rows) {
      if (lit <= 0) break;
      final edge = r.left + math.min(lit, r.width);
      final top = r.baseline - r.ascent - 4;
      final rect = Rect.fromLTRB(0, top, size.width, r.baseline + r.descent + 4);
      canvas.saveLayer(rect, Paint());
      bright.paint(canvas, Offset.zero);
      // Keep only what is sung, with a soft leading edge.
      final full = lit >= r.width;
      final mask = Paint()
        ..blendMode = BlendMode.dstIn
        ..shader = ui.Gradient.linear(
          Offset(full ? size.width : edge - feather, 0),
          Offset(full ? size.width + 1 : edge, 0),
          const [Colors.white, Colors.transparent],
        );
      canvas.drawRect(rect, mask);
      canvas.restore();
      lit -= r.width;
    }
  }

  @override
  bool shouldRepaint(_SweepPainter old) => old.progress != progress || old.bright.text != bright.text;
}

/// Three dots that breathe through an instrumental break.
class _Breath extends StatefulWidget {
  const _Breath({required this.active});
  final bool active;

  @override
  State<_Breath> createState() => _BreathState();
}

class _BreathState extends State<_Breath> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400));

  @override
  void initState() {
    super.initState();
    if (widget.active) _c.repeat();
  }

  @override
  void didUpdateWidget(_Breath old) {
    super.didUpdateWidget(old);
    if (widget.active && !_c.isAnimating) _c.repeat();
    if (!widget.active && _c.isAnimating) _c.stop();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 30,
      child: AnimatedBuilder(
        animation: _c,
        builder: (_, _) => Row(children: [
          for (var d = 0; d < 3; d++) ...[
            Builder(builder: (_) {
              final phase = widget.active ? math.sin((_c.value * 2 * math.pi) - d * 0.9) * 0.5 + 0.5 : 0.3;
              return Transform.scale(
                scale: 0.75 + phase * 0.45,
                child: Container(
                  width: 11,
                  height: 11,
                  decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.35 + phase * 0.6), shape: BoxShape.circle),
                ),
              );
            }),
            const SizedBox(width: 9),
          ],
        ]),
      ),
    );
  }
}

class _BarButton extends StatelessWidget {
  const _BarButton({required this.icon, required this.label, required this.color, required this.onTap});
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, color: color, size: 21),
          const SizedBox(height: 3),
          Text(label, style: TextStyle(color: color, fontSize: 11.5, fontWeight: FontWeight.w600)),
        ]),
      ),
    );
  }
}

/// The cover, blurred and darkened, filling the screen.
class _Backdrop extends StatelessWidget {
  const _Backdrop({required this.track});
  final Track track;

  @override
  Widget build(BuildContext context) {
    final url = track.thumb ?? track.artwork;
    // Static, but costly to draw (a big blur): paint it once, not with
    // every lyric frame.
    return RepaintBoundary(child: Stack(fit: StackFit.expand, children: [
      if (url != null)
        ImageFiltered(
          imageFilter: ImageFilter.blur(sigmaX: 70, sigmaY: 70, tileMode: TileMode.clamp),
          child: Image.network(url, fit: BoxFit.cover, cacheWidth: 200, errorBuilder: (_, _, _) => const SizedBox.shrink()),
        ),
      const DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0x99000000), Color(0x66000000), Color(0xCC000000)],
          ),
        ),
      ),
    ]));
  }
}
