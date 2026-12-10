import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/services.dart';
import 'package:iconsax_plus/iconsax_plus.dart';
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../core/format.dart';
import '../../core/platform.dart';
import '../../models/download_item.dart';
import '../../models/file_kind.dart';
import '../../services/download_manager.dart';
import '../../services/system_volume.dart';
import '../widgets/common.dart';

/// Full-screen player for downloaded videos and music.
///
/// Tap to show or hide controls, double-tap the sides to skip 10 seconds,
/// drag sideways to scrub, drag up and down on the right to change volume.
/// Plays through [queue] starting at [index].
class MediaPlayerScreen extends StatefulWidget {
  const MediaPlayerScreen({super.key, required this.manager, required this.queue, required this.index});

  final DownloadManager manager;
  final List<DownloadItem> queue;
  final int index;

  /// Platforms where the built-in player works.
  static bool get supported => Platform.isAndroid || Platform.isIOS || Platform.isMacOS;

  @override
  State<MediaPlayerScreen> createState() => _MediaPlayerScreenState();
}

const _speeds = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0];
const _skip = Duration(seconds: 10);

class _MediaPlayerScreenState extends State<MediaPlayerScreen> with TickerProviderStateMixin {
  late int _index = widget.index;
  VideoPlayerController? _c;
  String? _error;
  bool _controls = true;
  bool _locked = false;
  bool _loop = false;
  bool _remaining = false;
  double _speed = 1;
  double _volume = 1; // The phone's media volume on Android, the player's own elsewhere.
  bool _muted = false;
  bool _landscape = false;
  Timer? _hide;
  bool _endHandled = false;
  bool _awake = false;

  // Scrubbing (slider or horizontal drag): the time being previewed.
  Duration? _scrub;
  Duration _scrubFrom = Duration.zero;

  // Double-tap skip feedback.
  int _flashSide = 0; // -1 left, 1 right
  int _flashCount = 0;
  Timer? _flashTimer;
  late final AnimationController _flash = AnimationController(vsync: this, duration: const Duration(milliseconds: 550));

  // Volume drag feedback.
  bool _showVolume = false;
  Timer? _volumeTimer;

  late final AnimationController _bars = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400));

  DownloadItem get _item => widget.queue[_index];
  bool get _isAudio => _item.kind == FileKind.audio;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _hide?.cancel();
    _flashTimer?.cancel();
    _volumeTimer?.cancel();
    _c?.removeListener(_onTick);
    _c?.dispose();
    _keepAwake(false);
    _flash.dispose();
    _bars.dispose();
    if (Platforms.isMobile) {
      SystemChrome.setPreferredOrientations(const []);
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    }
    super.dispose();
  }

  Future<void> _load() async {
    final old = _c;
    old?.removeListener(_onTick);
    setState(() {
      _c = null;
      _error = null;
      _endHandled = false;
    });
    await old?.dispose();
    final path = _item.filePath;
    if (path == null || !File(path).existsSync()) {
      setState(() => _error = 'This file was moved or deleted.');
      return;
    }
    final c = VideoPlayerController.file(File(path), videoPlayerOptions: VideoPlayerOptions(allowBackgroundPlayback: _isAudio));
    try {
      await c.initialize();
    } catch (_) {
      await c.dispose();
      if (mounted) setState(() => _error = 'grabby cannot play this file. Try "Open with" to use another app.');
      return;
    }
    if (!mounted) {
      await c.dispose();
      return;
    }
    await c.setLooping(_loop);
    await c.setPlaybackSpeed(_speed);
    await c.setVolume(_playerGain);
    c.addListener(_onTick);
    setState(() => _c = c);
    if (Platforms.isMobile && !_isAudio) SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    await c.play();
    _bars.repeat();
    _scheduleHide();
    // A very low media volume makes videos sound silent: show the level.
    final system = await SystemVolume.get();
    if (system != null && mounted) {
      setState(() => _volume = system);
      if (system < 0.3 && !_muted) _flashVolume(const Duration(milliseconds: 2200));
    }
  }

  /// The player's own gain: full on Android (the phone's volume does the
  /// rest), the chosen level elsewhere, zero when muted.
  double get _playerGain => _muted ? 0 : (SystemVolume.supported ? 1 : _volume);

  void _flashVolume([Duration hold = const Duration(milliseconds: 900)]) {
    setState(() => _showVolume = true);
    _volumeTimer?.cancel();
    _volumeTimer = Timer(hold, () {
      if (mounted) setState(() => _showVolume = false);
    });
  }

  void _onTick() {
    final c = _c;
    if (c == null) return;
    final v = c.value;
    // Keep the screen on only while a video is actually playing.
    _keepAwake(v.isPlaying && !_isAudio);
    if (v.isPlaying) {
      if (!_bars.isAnimating) _bars.repeat();
    } else if (_bars.isAnimating) {
      _bars.stop();
    }
    final ended = v.isInitialized && v.duration > Duration.zero && v.position >= v.duration - const Duration(milliseconds: 200) && !v.isPlaying;
    if (ended && !_endHandled && !_loop) {
      _endHandled = true;
      if (_index < widget.queue.length - 1) {
        _go(_index + 1);
      } else {
        _showControls(stay: true);
      }
    }
  }

  void _keepAwake(bool on) {
    if (on == _awake) return;
    _awake = on;
    WakelockPlus.toggle(enable: on).catchError((_) {});
  }

  // ── Controls visibility ──────────────────────────────────────────────

  void _scheduleHide() {
    _hide?.cancel();
    if (_isAudio) return; // Music keeps its controls on screen.
    _hide = Timer(const Duration(seconds: 3), () {
      if (mounted && (_c?.value.isPlaying ?? false) && _scrub == null) setState(() => _controls = false);
    });
  }

  void _showControls({bool stay = false}) {
    setState(() => _controls = true);
    if (!stay) _scheduleHide();
  }

  void _toggleControls() {
    if (_isAudio) return;
    if (_controls) {
      _hide?.cancel();
      setState(() => _controls = false);
    } else {
      _showControls();
    }
  }

  // ── Actions ──────────────────────────────────────────────────────────

  void _go(int i) {
    if (i < 0 || i >= widget.queue.length) return;
    HapticFeedback.selectionClick();
    setState(() => _index = i);
    _load();
  }

  Future<void> _playPause() async {
    final c = _c;
    if (c == null) return;
    HapticFeedback.lightImpact();
    if (c.value.isPlaying) {
      await c.pause();
      _showControls(stay: true);
    } else {
      if (c.value.position >= c.value.duration - const Duration(milliseconds: 200)) await c.seekTo(Duration.zero);
      _endHandled = false;
      await c.play();
      _showControls();
    }
  }

  Duration _clamp(Duration d) {
    final max = _c?.value.duration ?? Duration.zero;
    if (d < Duration.zero) return Duration.zero;
    return d > max ? max : d;
  }

  Future<void> _seekBy(Duration by) async {
    final c = _c;
    if (c == null) return;
    _endHandled = false;
    await c.seekTo(_clamp(c.value.position + by));
  }

  void _doubleTapSkip(int side) {
    HapticFeedback.selectionClick();
    _seekBy(side < 0 ? -_skip : _skip);
    setState(() {
      _flashCount = _flashSide == side && _flashTimer?.isActive == true ? _flashCount + 1 : 1;
      _flashSide = side;
    });
    _flash.forward(from: 0);
    _flashTimer?.cancel();
    _flashTimer = Timer(const Duration(milliseconds: 700), () {
      if (mounted) setState(() => _flashSide = 0);
    });
  }

  Future<void> _setSpeed(double s) async {
    setState(() => _speed = s);
    await _c?.setPlaybackSpeed(s);
  }

  Future<void> _toggleLoop() async {
    HapticFeedback.selectionClick();
    setState(() => _loop = !_loop);
    await _c?.setLooping(_loop);
  }

  Future<void> _toggleMute() async {
    HapticFeedback.selectionClick();
    setState(() => _muted = !_muted);
    await _c?.setVolume(_playerGain);
  }

  void _rotate() {
    HapticFeedback.selectionClick();
    setState(() => _landscape = !_landscape);
    SystemChrome.setPreferredOrientations(_landscape
        ? const [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]
        : const [DeviceOrientation.portraitUp]);
  }

  void _toggleLock() {
    HapticFeedback.mediumImpact();
    setState(() => _locked = !_locked);
    _showControls();
  }

  Future<void> _openWith() async {
    await _c?.pause();
    await widget.manager.openFile(_item);
  }

  Future<void> _share() async {
    _hide?.cancel();
    if (!await widget.manager.share(_item) && mounted) {
      showToast(context, 'Could not share this file.', icon: IconsaxPlusBroken.warning_2, iconColor: Colors.orange);
    }
    _scheduleHide();
  }

  void _more() {
    _hide?.cancel();
    showActionSheet(
      context,
      title: _item.title,
      subtitle: _item.filename,
      actions: [
        SheetAction(IconsaxPlusBroken.export, 'Open with another app', _openWith),
        SheetAction(IconsaxPlusBroken.timer_1, 'Playback speed · ${_fmtSpeed(_speed)}×', _pickSpeed),
        SheetAction(_loop ? IconsaxPlusBroken.repeate_one : IconsaxPlusBroken.repeat, _loop ? 'Stop repeating' : 'Repeat', _toggleLoop),
      ],
    ).whenComplete(_scheduleHide);
  }

  Future<void> _pickSpeed() async {
    _hide?.cancel();
    final picked = await showModalBottomSheet<double>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (context) => _SpeedSheet(current: _speed),
    );
    if (picked != null) await _setSpeed(picked);
    _scheduleHide();
  }

  // ── Gestures ─────────────────────────────────────────────────────────

  void _onHDragStart(DragStartDetails d) {
    final c = _c;
    if (c == null || _locked) return;
    _hide?.cancel();
    setState(() {
      _scrubFrom = c.value.position;
      _scrub = c.value.position;
      _controls = true;
    });
  }

  void _onHDragUpdate(DragUpdateDetails d, double width) {
    final c = _c;
    if (c == null || _scrub == null) return;
    // A full-width swipe covers 90 seconds, or the whole clip if shorter.
    final span = math.min(c.value.duration.inMilliseconds, 90000);
    final delta = d.delta.dx / width * span;
    setState(() => _scrub = _clamp(_scrub! + Duration(milliseconds: delta.round())));
  }

  Future<void> _onHDragEnd([DragEndDetails? _]) async {
    final to = _scrub;
    if (to == null) return;
    _endHandled = false;
    await _c?.seekTo(to);
    if (mounted) setState(() => _scrub = null);
    _scheduleHide();
  }

  Future<void> _onVDragStart(DragStartDetails d) async {
    // The volume keys may have changed it since: start from the real level.
    final system = await SystemVolume.get();
    if (system != null && mounted) setState(() => _volume = system);
  }

  void _onVDragUpdate(DragUpdateDetails d, double height) {
    if (_locked || _c == null) return;
    final v = (_volume - d.delta.dy / (height * 0.6)).clamp(0.0, 1.0);
    final unmute = _muted && v > _volume;
    setState(() {
      _volume = v;
      if (unmute) _muted = false;
    });
    if (SystemVolume.supported) {
      SystemVolume.set(v);
      if (unmute) _c?.setVolume(_playerGain);
    } else {
      _c?.setVolume(_playerGain);
    }
    _flashVolume();
  }

  // ── Build ────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.space): _playPause,
          const SingleActivator(LogicalKeyboardKey.keyK): _playPause,
          const SingleActivator(LogicalKeyboardKey.arrowLeft): () => _seekBy(-const Duration(seconds: 5)),
          const SingleActivator(LogicalKeyboardKey.arrowRight): () => _seekBy(const Duration(seconds: 5)),
          const SingleActivator(LogicalKeyboardKey.keyJ): () => _seekBy(-_skip),
          const SingleActivator(LogicalKeyboardKey.keyL): () => _seekBy(_skip),
          const SingleActivator(LogicalKeyboardKey.keyM): _toggleMute,
          const SingleActivator(LogicalKeyboardKey.escape): () => Navigator.maybePop(context),
          const SingleActivator(LogicalKeyboardKey.keyN, shift: true): () => _go(_index + 1),
          const SingleActivator(LogicalKeyboardKey.keyP, shift: true): () => _go(_index - 1),
        },
        child: Focus(
          autofocus: true,
          child: MouseRegion(
            onHover: (_) {
              if (!_controls && Platforms.isDesktop) _showControls();
            },
            child: Scaffold(
              backgroundColor: Colors.black,
              body: LayoutBuilder(builder: (context, box) {
                return Stack(fit: StackFit.expand, children: [
                  _media(accent),
                  _gestures(box),
                  _skipFlash(box),
                  if (_scrub != null) _scrubBubble(),
                  _volumeIndicator(),
                  _overlay(accent),
                ]);
              }),
            ),
          ),
        ),
      ),
    );
  }

  Widget _media(Color accent) {
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(IconsaxPlusBroken.video_slash, color: Colors.white54, size: 44),
            const SizedBox(height: 14),
            Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70, fontSize: 15)),
            const SizedBox(height: 18),
            _Pill(icon: IconsaxPlusBroken.export_3, label: 'Open with…', onTap: _openWith),
          ]),
        ),
      );
    }
    final c = _c;
    if (_isAudio) return _AudioArt(item: _item, bars: _bars, accent: accent, playing: c?.value.isPlaying ?? false);
    if (c == null) return const Center(child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white70));
    return Center(
      child: AspectRatio(
        aspectRatio: c.value.aspectRatio == 0 ? 16 / 9 : c.value.aspectRatio,
        child: VideoPlayer(c),
      ),
    );
  }

  Widget _gestures(BoxConstraints box) {
    if (_locked) {
      return GestureDetector(behavior: HitTestBehavior.opaque, onTap: () => _showControls());
    }
    return Row(children: [
      for (final side in [-1, 0, 1])
        Expanded(
          flex: side == 0 ? 2 : 3,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _toggleControls,
            onDoubleTap: side == 0 ? _playPause : () => _doubleTapSkip(side),
            onHorizontalDragStart: _onHDragStart,
            onHorizontalDragUpdate: (d) => _onHDragUpdate(d, box.maxWidth),
            onHorizontalDragEnd: _onHDragEnd,
            onHorizontalDragCancel: _onHDragEnd,
            onVerticalDragStart: side == 1 ? _onVDragStart : null,
            onVerticalDragUpdate: side == 1 ? (d) => _onVDragUpdate(d, box.maxHeight) : null,
          ),
        ),
    ]);
  }

  Widget _skipFlash(BoxConstraints box) {
    if (_flashSide == 0) return const SizedBox.shrink();
    final left = _flashSide < 0;
    return IgnorePointer(
      child: Align(
        alignment: left ? Alignment.centerLeft : Alignment.centerRight,
        child: AnimatedBuilder(
          animation: _flash,
          builder: (context, _) {
            final t = Curves.easeOut.transform(_flash.value);
            return ClipPath(
              clipper: _SideClipper(left),
              child: Container(
                width: box.maxWidth * 0.38,
                height: box.maxHeight,
                color: Colors.white.withValues(alpha: 0.10 * (1 - t * 0.6)),
                alignment: Alignment.center,
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Row(mainAxisSize: MainAxisSize.min, children: [
                    for (var i = 0; i < 3; i++)
                      Opacity(
                        opacity: (1 - ((t * 3 - (left ? 2 - i : i)).abs()).clamp(0.0, 1.0)) * 0.7 + 0.3,
                        child: Icon(left ? Icons.arrow_left_rounded : Icons.arrow_right_rounded, color: Colors.white, size: 30),
                      ),
                  ]),
                  Text('${_flashCount * _skip.inSeconds} seconds',
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 13)),
                ]),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _scrubBubble() {
    final to = _scrub!;
    final diff = to - _scrubFrom;
    final sign = diff.isNegative ? '−' : '+';
    return IgnorePointer(
      child: Center(
        child: _Frost(
          radius: 18,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(formatDuration(to), style: const TextStyle(color: Colors.white, fontSize: 26, fontWeight: FontWeight.w700, fontFeatures: [FontFeature.tabularFigures()])),
            Text('$sign${formatDuration(diff.abs())}', style: const TextStyle(color: Colors.white70, fontSize: 13)),
          ]),
        ),
      ),
    );
  }

  Widget _volumeIndicator() {
    return IgnorePointer(
      child: AnimatedOpacity(
        opacity: _showVolume ? 1 : 0,
        duration: const Duration(milliseconds: 200),
        child: Align(
          // Right edge, above the transport row so it never covers Next.
          alignment: const Alignment(0.94, -0.42),
          child: _Frost(
            radius: 22,
            padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 10),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Icon(_muted || _volume == 0 ? IconsaxPlusBroken.volume_slash : _volume < 0.5 ? IconsaxPlusBroken.volume_low : IconsaxPlusBroken.volume_high,
                  color: Colors.white, size: 20),
              const SizedBox(height: 10),
              SizedBox(
                width: 6,
                height: 120,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(3),
                  child: Stack(alignment: Alignment.bottomCenter, children: [
                    Container(color: Colors.white24),
                    FractionallySizedBox(heightFactor: _volume, child: Container(color: Colors.white)),
                  ]),
                ),
              ),
              const SizedBox(height: 8),
              Text('${(_volume * 100).round()}', style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600)),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _overlay(Color accent) {
    final visible = _controls || _isAudio;
    return IgnorePointer(
      ignoring: !visible,
      child: AnimatedOpacity(
        opacity: visible ? 1 : 0,
        duration: const Duration(milliseconds: 220),
        child: _locked ? _lockedOverlay() : _controlsOverlay(accent),
      ),
    );
  }

  Widget _lockedOverlay() => SafeArea(
        child: Align(
          alignment: Alignment.centerLeft,
          child: Padding(
            padding: const EdgeInsets.only(left: 20),
            child: _CircleButton(icon: IconsaxPlusBroken.lock_1, size: 52, onTap: _toggleLock, tooltip: 'Unlock'),
          ),
        ),
      );

  Widget _controlsOverlay(Color accent) {
    final c = _c;
    final item = _item;
    final hasPrev = _index > 0, hasNext = _index < widget.queue.length - 1;
    return Stack(fit: StackFit.expand, children: [
      // Soft scrims so controls stay readable over bright video.
      if (!_isAudio) ...[
        const IgnorePointer(child: Align(alignment: Alignment.topCenter, child: _Scrim(top: true))),
        const IgnorePointer(child: Align(alignment: Alignment.bottomCenter, child: _Scrim(top: false))),
      ],
      SafeArea(
        child: Column(children: [
          // Top bar.
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 6, 8, 0),
            child: Row(children: [
              _CircleButton(icon: IconsaxPlusBroken.arrow_left, onTap: () => Navigator.maybePop(context), tooltip: 'Back'),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(item.title, maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 2),
                  Text(
                    [
                      if (widget.queue.length > 1) '${_index + 1} of ${widget.queue.length}',
                      if (item.total > 0) formatBytes(item.total),
                      fileExtension(item.filename).toUpperCase(),
                    ].join(' · '),
                    style: const TextStyle(color: Colors.white60, fontSize: 12.5),
                  ),
                ]),
              ),
              _SpeedChip(speed: _speed, onTap: _pickSpeed),
              const SizedBox(width: 6),
              if (widget.manager.canShare) ...[
                _CircleButton(icon: IconsaxPlusBroken.export_3, onTap: _share, tooltip: 'Share'),
                const SizedBox(width: 6),
              ],
              _CircleButton(icon: IconsaxPlusBroken.more, onTap: _more, tooltip: 'More'),
            ]),
          ),
          const Spacer(),
          // Transport (for music it sits just above the timeline).
          if (c != null)
            ValueListenableBuilder<VideoPlayerValue>(
              valueListenable: c,
              // Hidden while scrubbing so the time bubble has the centre.
              builder: (context, v, _) => AnimatedOpacity(
                opacity: _scrub == null ? 1 : 0,
                duration: const Duration(milliseconds: 150),
                child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                _CircleButton(icon: Icons.skip_previous_rounded, size: 46, onTap: hasPrev ? () => _go(_index - 1) : null, tooltip: 'Previous'),
                const SizedBox(width: 18),
                _CircleButton(icon: IconsaxPlusBroken.backward_10_seconds, size: 50, onTap: () => _seekBy(-_skip), tooltip: 'Back 10 seconds'),
                const SizedBox(width: 18),
                _PlayButton(playing: v.isPlaying, buffering: v.isBuffering && !v.isPlaying, onTap: _playPause),
                const SizedBox(width: 18),
                _CircleButton(icon: IconsaxPlusBroken.forward_10_seconds, size: 50, onTap: () => _seekBy(_skip), tooltip: 'Forward 10 seconds'),
                const SizedBox(width: 18),
                _CircleButton(icon: Icons.skip_next_rounded, size: 46, onTap: hasNext ? () => _go(_index + 1) : null, tooltip: 'Next'),
                ]),
              ),
            ),
          if (_isAudio) const SizedBox(height: 22) else const Spacer(),
          // Timeline and tools.
          if (c != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
              child: ValueListenableBuilder<VideoPlayerValue>(
                valueListenable: c,
                builder: (context, v, _) {
                  final pos = _scrub ?? v.position;
                  final dur = v.duration;
                  final buffered = v.buffered.isEmpty ? Duration.zero : v.buffered.last.end;
                  return Column(mainAxisSize: MainAxisSize.min, children: [
                    _Scrubber(
                      position: pos,
                      duration: dur,
                      buffered: buffered,
                      accent: accent,
                      onStart: () {
                        _hide?.cancel();
                        setState(() {
                          _scrubFrom = v.position;
                          _scrub = v.position;
                        });
                      },
                      onChanged: (d) => setState(() => _scrub = d),
                      onEnd: _onHDragEnd,
                    ),
                    const SizedBox(height: 4),
                    Row(children: [
                      Text(formatDuration(pos), style: _timeStyle),
                      const Spacer(),
                      GestureDetector(
                        onTap: () => setState(() => _remaining = !_remaining),
                        child: Text(_remaining ? '−${formatDuration(dur - pos)}' : formatDuration(dur), style: _timeStyle),
                      ),
                    ]),
                    const SizedBox(height: 6),
                    Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                      if (!_isAudio) _ToolButton(icon: _locked ? IconsaxPlusBroken.lock_1 : IconsaxPlusBroken.unlock, label: 'Lock', onTap: _toggleLock),
                      _ToolButton(icon: _loop ? IconsaxPlusBroken.repeate_one : IconsaxPlusBroken.repeat, label: _loop ? 'Repeat one' : 'Repeat', active: _loop, onTap: _toggleLoop),
                      _ToolButton(icon: _muted ? IconsaxPlusBroken.volume_slash : IconsaxPlusBroken.volume_high, label: _muted ? 'Muted' : 'Sound', active: _muted, onTap: _toggleMute),
                      _ToolButton(icon: IconsaxPlusBroken.timer_1, label: '${_fmtSpeed(_speed)}×', active: _speed != 1, onTap: _pickSpeed),
                      if (Platforms.isMobile && !_isAudio)
                        _ToolButton(icon: _landscape ? IconsaxPlusBroken.rotate_left : IconsaxPlusBroken.rotate_right, label: 'Rotate', onTap: _rotate),
                    ]),
                  ]);
                },
              ),
            ),
        ]),
      ),
    ]);
  }
}

const _timeStyle = TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w600, fontFeatures: [FontFeature.tabularFigures()]);

String _fmtSpeed(double s) => s == s.roundToDouble() ? s.toStringAsFixed(0) : s.toString();

// ── Pieces ───────────────────────────────────────────────────────────────

/// Frosted dark glass used for every floating control.
class _Frost extends StatelessWidget {
  const _Frost({required this.child, this.radius = 999, this.padding = EdgeInsets.zero});
  final Widget child;
  final double radius;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(radius),
              border: Border.all(color: Colors.white.withValues(alpha: 0.16), width: 0.8),
            ),
            child: Padding(padding: padding, child: child),
          ),
        ),
      );
}

class _CircleButton extends StatelessWidget {
  const _CircleButton({required this.icon, required this.onTap, this.size = 42, this.tooltip});
  final IconData icon;
  final VoidCallback? onTap;
  final double size;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    final button = _Pressable(
      onTap: onTap,
      child: Opacity(
        opacity: enabled ? 1 : 0.35,
        child: _Frost(
          child: SizedBox.square(dimension: size, child: Icon(icon, color: Colors.white, size: size * 0.46)),
        ),
      ),
    );
    return tooltip == null ? button : Tooltip(message: tooltip!, child: button);
  }
}

class _PlayButton extends StatelessWidget {
  const _PlayButton({required this.playing, required this.buffering, required this.onTap});
  final bool playing;
  final bool buffering;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return _Pressable(
      onTap: onTap,
      child: Container(
        width: 76,
        height: 76,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: Colors.white,
          boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.3), blurRadius: 24, offset: const Offset(0, 8))],
        ),
        child: buffering
            ? const Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.black87))
            : AnimatedSwitcher(
                duration: const Duration(milliseconds: 180),
                transitionBuilder: (child, a) => ScaleTransition(scale: a, child: FadeTransition(opacity: a, child: child)),
                child: Icon(
                  playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                  key: ValueKey(playing),
                  color: Colors.black,
                  size: 42,
                ),
              ),
      ),
    );
  }
}

/// Shrinks slightly while pressed.
class _Pressable extends StatefulWidget {
  const _Pressable({super.key, required this.child, required this.onTap});
  final Widget child;
  final VoidCallback? onTap;

  @override
  State<_Pressable> createState() => _PressableState();
}

class _PressableState extends State<_Pressable> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: widget.onTap == null ? null : (_) => setState(() => _down = true),
      onTapUp: widget.onTap == null ? null : (_) => setState(() => _down = false),
      onTapCancel: () => setState(() => _down = false),
      onTap: widget.onTap,
      child: AnimatedScale(
        scale: _down ? 0.88 : 1,
        duration: const Duration(milliseconds: 140),
        curve: Curves.easeOut,
        child: widget.child,
      ),
    );
  }
}

class _ToolButton extends StatelessWidget {
  const _ToolButton({required this.icon, required this.label, required this.onTap, this.active = false});
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    final color = onTap == null ? Colors.white30 : (active ? accent : Colors.white);
    return _Pressable(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, color: color, size: 22),
          const SizedBox(height: 4),
          Text(label, style: TextStyle(color: color.withValues(alpha: onTap == null ? 0.3 : 0.85), fontSize: 11, fontWeight: FontWeight.w500)),
        ]),
      ),
    );
  }
}

class _SpeedChip extends StatelessWidget {
  const _SpeedChip({required this.speed, required this.onTap});
  final double speed;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 200),
      child: speed == 1
          ? const SizedBox.shrink()
          : _Pressable(
              key: ValueKey(speed),
              onTap: onTap,
              child: _Frost(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                child: Text('${_fmtSpeed(speed)}×', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 13)),
              ),
            ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({required this.icon, required this.label, required this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => _Pressable(
        onTap: onTap,
        child: _Frost(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, color: Colors.white, size: 18),
            const SizedBox(width: 8),
            Text(label, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
          ]),
        ),
      );
}

class _Scrim extends StatelessWidget {
  const _Scrim({required this.top});
  final bool top;

  @override
  Widget build(BuildContext context) => Container(
        height: top ? 140 : 220,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: top ? Alignment.topCenter : Alignment.bottomCenter,
            end: top ? Alignment.bottomCenter : Alignment.topCenter,
            colors: [Colors.black.withValues(alpha: 0.55), Colors.black.withValues(alpha: 0)],
          ),
        ),
      );
}

/// Timeline with buffered range, a thumb that grows while dragging and a
/// time bubble above it.
class _Scrubber extends StatefulWidget {
  const _Scrubber({
    required this.position,
    required this.duration,
    required this.buffered,
    required this.accent,
    required this.onStart,
    required this.onChanged,
    required this.onEnd,
  });

  final Duration position, duration, buffered;
  final Color accent;
  final VoidCallback onStart;
  final ValueChanged<Duration> onChanged;
  final VoidCallback onEnd;

  @override
  State<_Scrubber> createState() => _ScrubberState();
}

class _ScrubberState extends State<_Scrubber> {
  bool _active = false;

  double _frac(Duration d) =>
      widget.duration.inMilliseconds == 0 ? 0 : (d.inMilliseconds / widget.duration.inMilliseconds).clamp(0.0, 1.0);

  void _update(double dx, double width) {
    final f = (dx / width).clamp(0.0, 1.0);
    widget.onChanged(Duration(milliseconds: (widget.duration.inMilliseconds * f).round()));
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, box) {
      final w = box.maxWidth;
      final played = _frac(widget.position);
      final buffered = _frac(widget.buffered);
      final track = _active ? 7.0 : 4.0;
      final thumb = _active ? 20.0 : 13.0;
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onHorizontalDragStart: (d) {
          HapticFeedback.selectionClick();
          setState(() => _active = true);
          widget.onStart();
          _update(d.localPosition.dx, w);
        },
        onHorizontalDragUpdate: (d) => _update(d.localPosition.dx, w),
        onHorizontalDragEnd: (_) {
          setState(() => _active = false);
          widget.onEnd();
        },
        onTapDown: (d) {
          widget.onStart();
          _update(d.localPosition.dx, w);
        },
        onTapUp: (_) => widget.onEnd(),
        child: SizedBox(
          height: 34,
          child: Stack(clipBehavior: Clip.none, alignment: Alignment.centerLeft, children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              height: track,
              decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(track)),
            ),
            AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              height: track,
              width: w * buffered,
              decoration: BoxDecoration(color: Colors.white38, borderRadius: BorderRadius.circular(track)),
            ),
            AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              height: track,
              width: math.max(track, w * played),
              decoration: BoxDecoration(color: widget.accent, borderRadius: BorderRadius.circular(track)),
            ),
            AnimatedPositioned(
              duration: _active ? Duration.zero : const Duration(milliseconds: 150),
              left: (w * played - thumb / 2).clamp(-thumb / 2, w - thumb / 2),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                width: thumb,
                height: thumb,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white,
                  boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.35), blurRadius: 8)],
                ),
              ),
            ),
          ]),
        ),
      );
    });
  }
}

/// Music view: artwork, title and live level bars.
class _AudioArt extends StatelessWidget {
  const _AudioArt({required this.item, required this.bars, required this.accent, required this.playing});
  final DownloadItem item;
  final AnimationController bars;
  final Color accent;
  final bool playing;

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final size = [mq.size.width * 0.72, 340.0, mq.size.height * 0.36].reduce(math.min);
    final thumb = item.thumbnail;
    return Container(
      color: const Color(0xFF0E1013),
      alignment: Alignment.topCenter,
      padding: EdgeInsets.only(top: mq.padding.top + 84, left: 28, right: 28),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        AnimatedScale(
          scale: playing ? 1 : 0.9,
          duration: const Duration(milliseconds: 420),
          curve: Curves.easeOutBack,
          child: Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(28),
              color: accent.withValues(alpha: 0.18),
              border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
              boxShadow: [BoxShadow(color: accent.withValues(alpha: playing ? 0.28 : 0.12), blurRadius: 60, offset: const Offset(0, 20))],
            ),
            clipBehavior: Clip.antiAlias,
            child: thumb != null
                ? Image.network(thumb, fit: BoxFit.cover, errorBuilder: (_, _, _) => _note(size))
                : _note(size),
          ),
        ),
        const SizedBox(height: 28),
        Text(item.title, maxLines: 2, textAlign: TextAlign.center, overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w700, height: 1.25)),
        const SizedBox(height: 18),
        SizedBox(
          height: 28,
          child: AnimatedBuilder(
            animation: bars,
            builder: (context, _) => Row(mainAxisSize: MainAxisSize.min, children: [
              for (var i = 0; i < 18; i++)
                Container(
                  width: 4,
                  margin: const EdgeInsets.symmetric(horizontal: 2),
                  height: playing ? 6 + 22 * (0.5 + 0.5 * math.sin(bars.value * math.pi * 2 * 2 + i * 0.9)).abs() * (0.4 + 0.6 * ((i * 7) % 5) / 4) : 6,
                  decoration: BoxDecoration(color: accent.withValues(alpha: 0.85), borderRadius: BorderRadius.circular(2)),
                ),
            ]),
          ),
        ),
      ]),
    );
  }

  Widget _note(double size) => Center(child: Icon(IconsaxPlusBroken.music, color: Colors.white70, size: size * 0.32));
}

class _SideClipper extends CustomClipper<Path> {
  _SideClipper(this.left);
  final bool left;

  @override
  Path getClip(Size s) {
    final r = Rect.fromLTWH(left ? -s.width : 0, -s.height * 0.1, s.width * 2, s.height * 1.2);
    return Path()..addOval(r);
  }

  @override
  bool shouldReclip(_SideClipper old) => old.left != left;
}

class _SpeedSheet extends StatelessWidget {
  const _SpeedSheet({required this.current});
  final double current;

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: _Frost(
          radius: 26,
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Playback speed', style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w700)),
            const SizedBox(height: 14),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final s in _speeds)
                _Pressable(
                  onTap: () => Navigator.pop(context, s),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                    decoration: BoxDecoration(
                      color: s == current ? accent : Colors.white.withValues(alpha: 0.10),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Text(s == 1 ? 'Normal' : '${_fmtSpeed(s)}×',
                        style: TextStyle(color: Colors.white, fontWeight: s == current ? FontWeight.w700 : FontWeight.w500)),
                  ),
                ),
            ]),
          ]),
        ),
      ),
    );
  }
}
