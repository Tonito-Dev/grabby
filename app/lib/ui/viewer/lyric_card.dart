import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:iconsax_plus/iconsax_plus.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import '../../services/music/track.dart';
import '../widgets/common.dart';
import '../widgets/mini_player.dart' show TrackArt;
import 'player_widgets.dart';

const _files = MethodChannel('grabby/files');

/// Opens a preview of [lines] as a shareable lyric card (an image sized for
/// a WhatsApp status or a chat), with a few looks to choose from.
///
/// [before] and [after] are the lines around the selection; the card can show
/// them faded so the quote keeps its place in the song.
Future<void> showLyricCard(BuildContext context, Track track, List<String> lines,
    {List<String> before = const [], List<String> after = const []}) {
  return Navigator.of(context).push(PageRouteBuilder<void>(
    opaque: false,
    transitionDuration: const Duration(milliseconds: 280),
    pageBuilder: (_, _, _) => LyricCardScreen(track: track, lines: lines, before: before, after: after),
    transitionsBuilder: (_, a, _, child) => FadeTransition(
      opacity: a,
      child: ScaleTransition(scale: Tween(begin: 0.96, end: 1.0).animate(CurvedAnimation(parent: a, curve: Curves.easeOutCubic)), child: child),
    ),
  ));
}

enum _Shape { story, square }

/// A look for the card: the blurred cover, or a colour gradient.
class _Look {
  const _Look(this.name, this.colors);
  final String name;
  final List<Color>? colors; // null: the song's blurred cover
}

const _looks = [
  _Look('Cover', null),
  _Look('Night', [Color(0xFF141E30), Color(0xFF243B55)]),
  _Look('Sunset', [Color(0xFFFF5F6D), Color(0xFFFFC371)]),
  _Look('Ocean', [Color(0xFF0F2027), Color(0xFF2C5364)]),
  _Look('Berry', [Color(0xFF8E2DE2), Color(0xFF4A00E0)]),
  _Look('Mint', [Color(0xFF11998E), Color(0xFF38EF7D)]),
];

class LyricCardScreen extends StatefulWidget {
  const LyricCardScreen({super.key, required this.track, required this.lines, this.before = const [], this.after = const []});
  final Track track;
  final List<String> lines;
  final List<String> before;
  final List<String> after;

  @override
  State<LyricCardScreen> createState() => _LyricCardScreenState();
}

class _LyricCardScreenState extends State<LyricCardScreen> {
  // A fresh key per look: while the switcher cross-fades, the old and new
  // cards are both on screen and must not share one.
  var _boundary = GlobalKey();

  void _change(VoidCallback fn) => setState(() {
        fn();
        _boundary = GlobalKey();
      });
  _Shape _shape = _Shape.story;
  int _look = 0;
  bool _busy = false;
  bool _nearby = true;

  bool get _hasNearby => widget.before.isNotEmpty || widget.after.isNotEmpty;

  Future<void> _share() async {
    if (_busy) return;
    setState(() => _busy = true);
    HapticFeedback.lightImpact();
    try {
      final box = _boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      // Render at 1080 px wide whatever the screen, sharp for any status.
      final ratio = 1080 / box.size.width;
      final image = await box.toImage(pixelRatio: ratio);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      final dir = await getTemporaryDirectory();
      final safe = widget.track.title.replaceAll(RegExp(r'[^\w\- ]+'), '').trim();
      final file = File('${dir.path}/lyrics ${safe.isEmpty ? 'card' : safe}.png');
      await file.writeAsBytes(png!.buffer.asUint8List(), flush: true);
      final ok = await _files.invokeMethod<bool>('share', {'path': file.path, 'mime': 'image/png'}) ?? false;
      if (!ok && mounted) showToast(context, 'Could not open sharing', icon: IconsaxPlusBroken.danger);
    } catch (_) {
      if (mounted) showToast(context, 'Could not make the image', icon: IconsaxPlusBroken.danger);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _copyText() async {
    final credit = [widget.track.title, widget.track.artist].whereType<String>().join(', ');
    await Clipboard.setData(ClipboardData(text: '${widget.lines.join('\n')}\n\n— $credit'));
    if (mounted) showToast(context, 'Lyrics copied', icon: IconsaxPlusBroken.copy_success);
  }

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    // Controls follow the phone's font size, but only up to a point, so the
    // buttons keep their shape on large-text phones.
    final mq = MediaQuery.of(context);
    return MediaQuery(
      data: mq.copyWith(textScaler: mq.textScaler.clamp(maxScaleFactor: 1.15)),
      child: Scaffold(
      backgroundColor: Colors.black.withValues(alpha: 0.88),
      body: SafeArea(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: Row(children: [
              CircleButton(icon: IconsaxPlusBroken.close_circle, size: 40, tooltip: 'Close', onTap: () => Navigator.of(context).pop()),
              const Spacer(),
              Flexible(flex: 8, child: FittedBox(fit: BoxFit.scaleDown, child: _ShapeSwitch(shape: _shape, onChanged: (s) => _change(() => _shape = s)))),
              const Spacer(),
              if (_hasNearby)
                CircleButton(
                  icon: _nearby ? IconsaxPlusBold.textalign_justifycenter : IconsaxPlusBroken.textalign_justifycenter,
                  size: 40,
                  tooltip: _nearby ? 'Hide nearby lines' : 'Show nearby lines',
                  onTap: () {
                    HapticFeedback.selectionClick();
                    _change(() => _nearby = !_nearby);
                    showToast(context, _nearby ? 'Showing nearby lines' : 'Only the selected lines', icon: IconsaxPlusBroken.textalign_justifycenter);
                  },
                )
              else
                const SizedBox(width: 40),
            ]),
          ),
          Expanded(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 16),
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 260),
                  child: AspectRatio(
                    key: ValueKey('${_shape.name}-$_look-$_nearby'),
                    aspectRatio: _shape == _Shape.story ? 9 / 16 : 1,
                    child: Container(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(18),
                        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.5), blurRadius: 30, offset: const Offset(0, 14))],
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(18),
                        child: RepaintBoundary(
                          key: _boundary,
                          child: _Card(
                            track: widget.track,
                            lines: widget.lines,
                            before: _nearby ? widget.before : const [],
                            after: _nearby ? widget.after : const [],
                            look: _looks[_look],
                            story: _shape == _Shape.story,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          SizedBox(
            height: 72,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 20),
              itemCount: _looks.length,
              separatorBuilder: (_, _) => const SizedBox(width: 12),
              itemBuilder: (context, i) => _LookDot(
                look: _looks[i],
                track: widget.track,
                selected: i == _look,
                accent: accent,
                onTap: () {
                  HapticFeedback.selectionClick();
                  _change(() => _look = i);
                },
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 16),
            child: Row(children: [
              Expanded(
                child: _Action(icon: IconsaxPlusBroken.copy, label: 'Copy text', onTap: _copyText),
              ),
              const SizedBox(width: 12),
              Expanded(
                flex: 2,
                child: _Action(
                  icon: IconsaxPlusBold.export_3,
                  label: _busy ? 'Preparing…' : 'Share image',
                  filled: true,
                  color: accent,
                  onTap: _share,
                ),
              ),
            ]),
          ),
        ]),
      ),
    ));
  }
}

/// The card itself: what ends up in the image.
class _Card extends StatelessWidget {
  const _Card({required this.track, required this.lines, required this.before, required this.after, required this.look, required this.story});
  final Track track;
  final List<String> lines;
  final List<String> before;
  final List<String> after;
  final _Look look;
  final bool story;

  @override
  Widget build(BuildContext context) {
    // The card is an image: the phone's font size setting must not change
    // it (it used to push long quotes off the card).
    return MediaQuery.withNoTextScaling(child: LayoutBuilder(builder: (context, box) {
      // Everything scales with the card, so the image looks the same at
      // any size.
      final u = box.maxWidth / 100;
      final cover = track.cover ?? track.thumb;
      return Stack(fit: StackFit.expand, children: [
        if (look.colors == null && cover != null) ...[
          ImageFiltered(
            imageFilter: ui.ImageFilter.blur(sigmaX: 40, sigmaY: 40, tileMode: TileMode.clamp),
            child: Image.network(cover, fit: BoxFit.cover, cacheWidth: 300, errorBuilder: (_, _, _) => const ColoredBox(color: Color(0xFF1B1F27))),
          ),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0x55000000), Color(0x33000000), Color(0x99000000)],
              ),
            ),
          ),
        ] else
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: look.colors ?? const [Color(0xFF1B1F27), Color(0xFF2B313C)],
              ),
            ),
          ),
        Padding(
          padding: EdgeInsets.fromLTRB(8 * u, (story ? 14 : 8) * u, 8 * u, (story ? 12 : 7) * u),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(2.4 * u),
                child: TrackArt(track: track, size: 13 * u, radius: 2.4 * u),
              ),
              SizedBox(width: 3.5 * u),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(track.title, maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: Colors.white, fontSize: 4.4 * u, fontWeight: FontWeight.w800)),
                  if ((track.artist ?? '').isNotEmpty)
                    Text(track.artist!, maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: Colors.white.withValues(alpha: 0.75), fontSize: 3.6 * u, fontWeight: FontWeight.w500)),
                ]),
              ),
            ]),
            SizedBox(height: 4 * u),
            Expanded(child: _LyricBlock(lines: lines, before: before, after: after, u: u)),
            SizedBox(height: 4 * u),
            Row(children: [
              Icon(IconsaxPlusBold.music, color: Colors.white.withValues(alpha: 0.8), size: 3.6 * u),
              SizedBox(width: 1.5 * u),
              Text('Grabby', style: TextStyle(color: Colors.white.withValues(alpha: 0.8), fontSize: 3.2 * u, fontWeight: FontWeight.w700, letterSpacing: 0.1 * u)),
            ]),
          ]),
        ),
      ]);
    }));
  }
}

/// The quote, with the nearby lines faded above and below it. The font size
/// is the largest that fits the space, so nothing ever spills off the card;
/// if even the smallest size cannot fit, the nearby lines go first.
class _LyricBlock extends StatelessWidget {
  const _LyricBlock({required this.lines, required this.before, required this.after, required this.u});
  final List<String> lines;
  final List<String> before;
  final List<String> after;
  final double u;

  static const _height = 1.22;

  TextStyle _main(double size) => TextStyle(
        color: Colors.white,
        fontSize: size,
        height: _height,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.02 * size,
        shadows: [Shadow(color: Colors.black.withValues(alpha: 0.25), blurRadius: 2 * u)],
      );

  TextStyle _faded(double size, double alpha) => TextStyle(
        color: Colors.white.withValues(alpha: alpha),
        fontSize: size * 0.78,
        height: _height,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.015 * size,
      );

  double _measure(String text, TextStyle style, double width) {
    final p = TextPainter(text: TextSpan(text: text, style: style), textDirection: TextDirection.ltr, textScaler: TextScaler.noScaling)
      ..layout(maxWidth: width);
    final h = p.height;
    p.dispose();
    return h;
  }

  double _gap(double size) => size * 0.55;

  /// Total height of the block at [size], with or without the nearby lines.
  double _total(double size, double width, bool nearby) {
    var h = _measure(lines.join('\n'), _main(size), width);
    if (nearby) {
      for (final l in [...before, ...after]) {
        h += _measure(l, _faded(size, 1), width);
      }
      if (before.isNotEmpty) h += _gap(size);
      if (after.isNotEmpty) h += _gap(size);
    }
    return h;
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, box) {
      final w = box.maxWidth, maxH = box.maxHeight;
      final count = lines.join().length;
      final start = (count > 220 ? 6.2 : count > 120 ? 7.2 : 8.4) * u;
      final floor = 3.4 * u;

      var nearby = before.isNotEmpty || after.isNotEmpty;
      var size = start;
      bool fits() => _total(size, w, nearby) <= maxH;
      while (!fits() && size > floor) {
        size = (size * 0.94).clamp(floor, start);
        if (size == floor) break;
      }
      if (!fits() && nearby) {
        // Drop the nearby lines and try again from the top.
        nearby = false;
        size = start;
        while (!fits() && size > floor) {
          size = (size * 0.94).clamp(floor, start);
          if (size == floor) break;
        }
      }

      // Lines nearer the quote are a little brighter than the outer ones.
      List<Widget> faded(List<String> ls, {required bool above}) => [
            for (var i = 0; i < ls.length; i++)
              Text(ls[i], style: _faded(size, above ? (i == ls.length - 1 ? 0.42 : 0.24) : (i == 0 ? 0.42 : 0.24))),
          ];

      // Centred in the space; the (never needed) scroll view only makes sure
      // an overflow warning can never be painted into an image.
      return Align(
        alignment: Alignment.centerLeft,
        child: SingleChildScrollView(
          physics: const NeverScrollableScrollPhysics(),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (nearby && before.isNotEmpty) ...[...faded(before, above: true), SizedBox(height: _gap(size))],
              Text(lines.join('\n'), style: _main(size)),
              if (nearby && after.isNotEmpty) ...[SizedBox(height: _gap(size)), ...faded(after, above: false)],
            ],
          ),
        ),
      );
    });
  }
}

class _ShapeSwitch extends StatelessWidget {
  const _ShapeSwitch({required this.shape, required this.onChanged});
  final _Shape shape;
  final ValueChanged<_Shape> onChanged;

  @override
  Widget build(BuildContext context) {
    Widget item(_Shape s, String label) {
      final on = s == shape;
      return GestureDetector(
        onTap: () => onChanged(s),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          decoration: BoxDecoration(color: on ? Colors.white : Colors.transparent, borderRadius: BorderRadius.circular(16)),
          child: Text(label, style: TextStyle(color: on ? Colors.black : Colors.white70, fontWeight: FontWeight.w700, fontSize: 13)),
        ),
      );
    }

    return Frost(
      radius: 20,
      padding: const EdgeInsets.all(3),
      child: Row(mainAxisSize: MainAxisSize.min, children: [item(_Shape.story, 'Status'), item(_Shape.square, 'Square')]),
    );
  }
}

class _LookDot extends StatelessWidget {
  const _LookDot({required this.look, required this.track, required this.selected, required this.accent, required this.onTap});
  final _Look look;
  final Track track;
  final bool selected;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          width: 40,
          height: 40,
          padding: const EdgeInsets.all(2.5),
          decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: selected ? Colors.white : Colors.transparent, width: 2)),
          child: ClipOval(
            child: look.colors == null
                ? TrackArt(track: track, size: 36, radius: 18)
                : DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(colors: look.colors!))),
          ),
        ),
        const SizedBox(height: 4),
        Text(look.name, style: TextStyle(color: selected ? Colors.white : Colors.white54, fontSize: 10.5, fontWeight: FontWeight.w600)),
      ]),
    );
  }
}

class _Action extends StatelessWidget {
  const _Action({required this.icon, required this.label, required this.onTap, this.filled = false, this.color});
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool filled;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: onTap,
      child: Container(
        height: 52,
        decoration: BoxDecoration(
          color: filled ? color : Colors.white.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(18),
        ),
        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(icon, color: Colors.white, size: 19),
          const SizedBox(width: 8),
          Flexible(
            child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 15)),
          ),
        ]),
      ),
    );
  }
}
