import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../theme/neu_theme.dart';

/// grabby's original mark (a fast "G" with speed lines and a download
/// badge), redrawn as flat vectors. No background tile: the gap around the
/// badge is cut out with real transparency, so the mark sits cleanly on any
/// background. Coordinates follow the original 1254 px artwork, framed by a
/// square around the drawing. Exported PNGs and app icons are rendered from
/// this painter by tool/render_icons_test.dart.
class GrabbyMarkPainter extends CustomPainter {
  const GrabbyMarkPainter({required this.letter, required this.badge, required this.trail});

  /// The G and its speed lines.
  final Color letter;

  /// The download arrow and tray.
  final Color badge;

  /// The two faint outer speed lines.
  final Color trail;

  /// Square around the artwork in source coordinates.
  static const Rect _frame = Rect.fromLTWH(208, 229, 800, 800);

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide;
    final bounds = Offset((size.width - s) / 2, (size.height - s) / 2) & Size.square(s);
    canvas.saveLayer(bounds, Paint());
    canvas.translate(bounds.left, bounds.top);
    canvas.scale(s / _frame.width);
    canvas.translate(-_frame.left, -_frame.top);

    Paint pen(Color c, double w) => Paint()
      ..color = c
      ..style = PaintingStyle.stroke
      ..strokeWidth = w
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    // Speed lines first, so the G sits over their right ends.
    final faint = pen(trail, 22);
    canvas.drawLine(const Offset(344, 403), const Offset(495, 403), faint);
    canvas.drawLine(const Offset(344, 813), const Offset(495, 813), faint);
    canvas.drawCircle(const Offset(276, 471), 16, Paint()..color = letter);
    canvas.drawLine(const Offset(335, 478), const Offset(495, 478), pen(letter, 40));
    canvas.drawLine(const Offset(242, 563), const Offset(495, 563), pen(letter, 42));
    canvas.drawLine(const Offset(288, 655), const Offset(495, 655), pen(letter, 30));
    canvas.drawLine(const Offset(262, 735), const Offset(495, 735), pen(letter, 40));

    // The G: top terminal, round back, lower bowl, then the crossbar.
    const c = Offset(690, 612);
    const r = 215.0;
    canvas.drawPath(
      Path()
        ..moveTo(895, 397)
        ..lineTo(c.dx, c.dy - r)
        ..arcTo(Rect.fromCircle(center: c, radius: r), -math.pi / 2, -math.pi * 1.39, false)
        ..lineTo(902, 606)
        ..lineTo(724, 606),
      pen(letter, 114),
    );

    // Download badge, with a transparent gap cut around it.
    final arrow = Path()
      ..moveTo(897, 690)
      ..lineTo(897, 845)
      ..moveTo(848, 798)
      ..lineTo(897, 847)
      ..lineTo(946, 798);
    final tray = Path()
      ..moveTo(818, 868)
      ..lineTo(818, 900)
      ..lineTo(978, 900)
      ..lineTo(978, 868);
    final cut = pen(const Color(0xFF000000), 76)..blendMode = BlendMode.clear;
    canvas.drawPath(arrow, cut);
    canvas.drawPath(tray, cut..strokeWidth = 66);
    canvas.drawPath(arrow, pen(badge, 46));
    canvas.drawPath(tray, pen(badge, 36));
    canvas.restore();
  }

  @override
  bool shouldRepaint(GrabbyMarkPainter old) =>
      old.letter != letter || old.badge != badge || old.trail != trail;
}

class GrabbyMark extends StatelessWidget {
  const GrabbyMark({super.key, this.size = 32});
  final double size;

  @override
  Widget build(BuildContext context) {
    // Follows the theme engine: G in the accent, badge in the text colour.
    final neu = context.neu;
    return RepaintBoundary(
      child: CustomPaint(
        size: Size.square(size),
        painter: GrabbyMarkPainter(
          letter: neu.accent,
          badge: neu.textPrimary,
          trail: neu.textTertiary.withValues(alpha: 0.6),
        ),
      ),
    );
  }
}

/// The name, set as a wordmark rather than a label: tight tracking and a
/// slightly heavier weight so it reads as one shape next to the mark.
class GrabbyWordmark extends StatelessWidget {
  const GrabbyWordmark({super.key, this.size = 22});
  final double size;

  @override
  Widget build(BuildContext context) {
    return Text(
      'grabby',
      style: TextStyle(
        fontFamily: 'Geist',
        fontSize: size,
        height: 1,
        fontWeight: FontWeight.w600,
        letterSpacing: -size * 0.045,
        color: context.neu.textPrimary,
      ),
    );
  }
}

class GrabbyLogo extends StatelessWidget {
  const GrabbyLogo({super.key, this.markSize = 46, this.textSize = 24});
  final double markSize;
  final double textSize;

  @override
  Widget build(BuildContext context) {
    return Row(mainAxisSize: MainAxisSize.min, children: [
      GrabbyMark(size: markSize),
      SizedBox(width: markSize * 0.18),
      Padding(
        // Optical alignment: lowercase sits on the baseline, so nudge up.
        padding: EdgeInsets.only(bottom: textSize * 0.12),
        child: GrabbyWordmark(size: textSize),
      ),
    ]);
  }
}
