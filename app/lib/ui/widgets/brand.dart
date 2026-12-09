import 'package:material_ui/material_ui.dart';

import '../theme/neu_theme.dart';

/// grabby's mark: a lowercase "g" whose stem runs down into a download
/// arrow, on an Apple-style continuous-corner tile. Drawn as vectors so it
/// stays sharp everywhere; the launcher and tray icons are rendered from
/// this same painter (see tool/render_icons_test.dart).
class GrabbyMarkPainter extends CustomPainter {
  const GrabbyMarkPainter({
    required this.tile,
    required this.glyph,
    Color? arrow,
    this.tileVisible = true,
  }) : arrow = arrow ?? glyph;

  final Color tile;
  final Color glyph;

  /// Colour of the descender arrow; the "g" itself uses [glyph].
  final Color arrow;
  final bool tileVisible;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide;
    canvas.save();
    canvas.translate((size.width - s) / 2, (size.height - s) / 2);

    if (tileVisible) {
      canvas.drawRSuperellipse(
        RSuperellipse.fromRectAndRadius(Offset.zero & Size.square(s), Radius.circular(s * 0.235)),
        Paint()..color = tile,
      );
    }

    final stroke = s * 0.084;
    final pen = Paint()
      ..color = glyph
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    // Bowl of a single-storey "g".
    final bowl = Offset(s * 0.435, s * 0.352);
    final r = s * 0.142;
    canvas.drawCircle(bowl, r, pen);

    // Stem from the top of the bowl; its descender is the download arrow.
    final stemX = bowl.dx + r;
    final top = bowl.dy - r;
    final tip = s * 0.79;
    canvas.drawLine(Offset(stemX, top), Offset(stemX, bowl.dy + r), pen);

    // The arrow starts square where the bowl ends, so the "g" stays one
    // colour and the descender becomes the download arrow.
    final arrowPen = Paint()
      ..color = arrow
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.butt
      ..strokeJoin = StrokeJoin.round;
    canvas.drawLine(Offset(stemX, bowl.dy + r), Offset(stemX, tip), arrowPen);
    arrowPen.strokeCap = StrokeCap.round;

    final wing = s * 0.122;
    canvas.drawPath(
      Path()
        ..moveTo(stemX - wing, tip - wing)
        ..lineTo(stemX, tip)
        ..lineTo(stemX + wing, tip - wing),
      arrowPen,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(GrabbyMarkPainter old) =>
      old.tile != tile || old.glyph != glyph || old.arrow != arrow || old.tileVisible != tileVisible;
}

/// Brand colours: midnight tile, white "g", mint arrow. Fixed in both
/// themes, like an app icon.
const kBrandTile = Color(0xFF161B24);
const kBrandGlyph = Color(0xFFFFFFFF);
const kBrandArrow = Color(0xFF3EE6C8);

class GrabbyMark extends StatelessWidget {
  const GrabbyMark({super.key, this.size = 32});
  final double size;

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: CustomPaint(
        size: Size.square(size),
        painter: const GrabbyMarkPainter(tile: kBrandTile, glyph: kBrandGlyph, arrow: kBrandArrow),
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
        fontWeight: FontWeight.w700,
        letterSpacing: -size * 0.055,
        color: context.neu.textPrimary,
      ),
    );
  }
}

class GrabbyLogo extends StatelessWidget {
  const GrabbyLogo({super.key, this.markSize = 34, this.textSize = 23});
  final double markSize;
  final double textSize;

  @override
  Widget build(BuildContext context) {
    return Row(mainAxisSize: MainAxisSize.min, children: [
      GrabbyMark(size: markSize),
      SizedBox(width: markSize * 0.32),
      Padding(
        // Optical alignment: lowercase sits on the baseline, so nudge up.
        padding: EdgeInsets.only(bottom: textSize * 0.12),
        child: GrabbyWordmark(size: textSize),
      ),
    ]);
  }
}
