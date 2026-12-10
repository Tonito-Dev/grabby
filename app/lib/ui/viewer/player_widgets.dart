import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Controls shared by the video player and the music player: dark frosted
/// glass buttons, the timeline and the speed picker.

const kSpeeds = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0];

const kTimeStyle = TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w600, fontFeatures: [FontFeature.tabularFigures()]);

String fmtSpeed(double s) => s == s.roundToDouble() ? s.toStringAsFixed(0) : s.toString();

// ── Pieces ───────────────────────────────────────────────────────────────

/// Frosted dark glass used for every floating control.
class Frost extends StatelessWidget {
  const Frost({super.key, required this.child, this.radius = 999, this.padding = EdgeInsets.zero});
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

class CircleButton extends StatelessWidget {
  const CircleButton({super.key, required this.icon, required this.onTap, this.size = 42, this.tooltip});
  final IconData icon;
  final VoidCallback? onTap;
  final double size;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    final button = Pressable(
      onTap: onTap,
      child: Opacity(
        opacity: enabled ? 1 : 0.35,
        child: Frost(
          child: SizedBox.square(dimension: size, child: Icon(icon, color: Colors.white, size: size * 0.46)),
        ),
      ),
    );
    return tooltip == null ? button : Tooltip(message: tooltip!, child: button);
  }
}

class PlayButton extends StatelessWidget {
  const PlayButton({super.key, required this.playing, required this.buffering, required this.onTap});
  final bool playing;
  final bool buffering;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Pressable(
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
class Pressable extends StatefulWidget {
  const Pressable({super.key, required this.child, required this.onTap});
  final Widget child;
  final VoidCallback? onTap;

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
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

class ToolButton extends StatelessWidget {
  const ToolButton({super.key, required this.icon, required this.label, required this.onTap, this.active = false});
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    final color = onTap == null ? Colors.white30 : (active ? accent : Colors.white);
    return Pressable(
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

/// Timeline with buffered range, a thumb that grows while dragging and a
/// time bubble above it.
class Scrubber extends StatefulWidget {
  const Scrubber({super.key, 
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
  State<Scrubber> createState() => _ScrubberState();
}

class _ScrubberState extends State<Scrubber> {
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

class SpeedSheet extends StatelessWidget {
  const SpeedSheet({super.key, required this.current});
  final double current;

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Frost(
          radius: 26,
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Playback speed', style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w700)),
            const SizedBox(height: 14),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final s in kSpeeds)
                Pressable(
                  onTap: () => Navigator.pop(context, s),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                    decoration: BoxDecoration(
                      color: s == current ? accent : Colors.white.withValues(alpha: 0.10),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Text(s == 1 ? 'Normal' : '${fmtSpeed(s)}×',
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
