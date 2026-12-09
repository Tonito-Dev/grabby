import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../theme/neu_theme.dart';

/// Liquid-glass surfaces in the spirit of Apple's design.
///
/// [Glass] blurs and lightly saturates whatever is behind it, tints it, and
/// draws a specular rim (bright on the top-left edge, fading round the
/// shape) plus a soft sheen on the upper half. It costs a backdrop blur, so
/// it is used only for the floating layer: tab bar, buttons, toasts,
/// sidebar. Content cards use [Glass.frosted], which looks the same over the
/// app's soft background but skips the blur, so long lists stay cheap.
class Glass extends StatelessWidget {
  const Glass({
    super.key,
    required this.child,
    this.radius = 24,
    this.circle = false,
    this.padding,
    this.width,
    this.height,
    this.blur = 22,
    this.tint,
    this.shadow = true,
  }) : _blurred = true;

  /// Same look without a live backdrop blur (content cards).
  const Glass.frosted({
    super.key,
    required this.child,
    this.radius = 20,
    this.circle = false,
    this.padding,
    this.width,
    this.height,
    this.tint,
    this.shadow = true,
  })  : blur = 0,
        _blurred = false;

  final Widget child;
  final double radius;
  final bool circle;
  final EdgeInsetsGeometry? padding;
  final double? width;
  final double? height;
  final double blur;

  /// Overrides the glass tint (for example a coloured button).
  final Color? tint;
  final bool shadow;
  final bool _blurred;

  @override
  Widget build(BuildContext context) {
    final neu = context.neu;
    final dark = neu.isDark;
    final r = circle ? 999.0 : radius;
    final fill = tint ??
        (_blurred
            ? (dark ? const Color(0xFF2A2F38).withValues(alpha: 0.55) : Colors.white.withValues(alpha: 0.50))
            : (dark ? Colors.white.withValues(alpha: 0.045) : Colors.white.withValues(alpha: 0.58)));

    Widget body = CustomPaint(
      foregroundPainter: _RimPainter(radius: r, circle: circle, dark: dark),
      child: Container(
        width: width,
        height: height,
        padding: padding,
        decoration: BoxDecoration(
          color: fill,
          shape: circle ? BoxShape.circle : BoxShape.rectangle,
          borderRadius: circle ? null : BorderRadius.circular(r),
          // Sheen: light catching the upper half of the glass.
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Color.alphaBlend(Colors.white.withValues(alpha: dark ? 0.06 : 0.22), fill),
              fill,
              fill,
            ],
            stops: const [0, 0.5, 1],
          ),
        ),
        child: child,
      ),
    );

    if (_blurred) {
      final filter = ui.ImageFilter.compose(
        outer: ui.ImageFilter.blur(sigmaX: blur, sigmaY: blur),
        inner: const ui.ColorFilter.matrix(_saturate),
      );
      body = BackdropFilter(filter: filter, child: body);
    }
    body = circle
        ? ClipOval(child: body)
        : ClipRRect(borderRadius: BorderRadius.circular(r), child: body);

    if (!shadow) return body;
    return DecoratedBox(
      decoration: BoxDecoration(
        shape: circle ? BoxShape.circle : BoxShape.rectangle,
        borderRadius: circle ? null : BorderRadius.circular(r),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: dark ? 0.35 : (_blurred ? 0.10 : 0.06)),
            blurRadius: _blurred ? 28 : 18,
            offset: Offset(0, _blurred ? 10 : 6),
          ),
        ],
      ),
      child: body,
    );
  }

  // Saturation ×1.35, so colours behind the glass stay vivid through the blur.
  static const _saturate = <double>[
    1.2756, -0.2503, -0.0253, 0, 0, //
    -0.0744, 1.0997, -0.0253, 0, 0, //
    -0.0744, -0.2503, 1.3247, 0, 0, //
    0, 0, 0, 1, 0,
  ];
}

/// The glass edge: a thin rim that is brightest top-left and bottom-right,
/// like light passing through the curved edge of a lens.
class _RimPainter extends CustomPainter {
  const _RimPainter({required this.radius, required this.circle, required this.dark});
  final double radius;
  final bool circle;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(0.6);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: dark
            ? [
                Colors.white.withValues(alpha: 0.28),
                Colors.white.withValues(alpha: 0.04),
                Colors.white.withValues(alpha: 0.03),
                Colors.white.withValues(alpha: 0.14),
              ]
            : [
                Colors.white.withValues(alpha: 1),
                Colors.white.withValues(alpha: 0.35),
                Colors.white.withValues(alpha: 0.2),
                Colors.white.withValues(alpha: 0.75),
              ],
        stops: const [0, 0.35, 0.65, 1],
      ).createShader(rect);
    if (circle) {
      canvas.drawOval(rect, paint);
    } else {
      canvas.drawRRect(RRect.fromRectAndRadius(rect, Radius.circular(radius - 0.6)), paint);
    }
  }

  @override
  bool shouldRepaint(_RimPainter old) => old.radius != radius || old.dark != dark;
}

/// Fill for frosted (unblurred) glass on the app background.
Color glassFill(NeuTheme neu) =>
    neu.isDark ? Colors.white.withValues(alpha: 0.05) : Colors.white.withValues(alpha: 0.58);

/// A pressed or recessed glass surface.
Color glassWell(NeuTheme neu) =>
    neu.isDark ? Colors.black.withValues(alpha: 0.22) : const Color(0xFF1C2230).withValues(alpha: 0.045);

/// Thin bright edge for glass shapes drawn with a BoxDecoration.
Border glassBorder(NeuTheme neu, {bool well = false}) => Border.all(
      color: neu.isDark
          ? Colors.white.withValues(alpha: well ? 0.04 : 0.09)
          : Colors.white.withValues(alpha: well ? 0.55 : 0.9),
      width: 0.8,
    );

/// Soft drop shadow that lifts glass off the background.
List<BoxShadow> glassShadow(NeuTheme neu, {double depth = 1}) => depth < 0.01
    ? const []
    : [
        BoxShadow(
          color: Colors.black.withValues(alpha: (neu.isDark ? 0.32 : 0.07) * depth.clamp(0.3, 1.5)),
          blurRadius: 14 * depth,
          offset: Offset(0, 4 * depth),
        ),
      ];

/// The soft backdrop the glass sits on: the theme background with two very
/// faint glows in the accent colours. Static and painted once.
class AmbientBackground extends StatelessWidget {
  const AmbientBackground({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final neu = context.neu;
    final a = neu.isDark ? 0.14 : 0.10;
    return RepaintBoundary(
      child: DecoratedBox(
        decoration: BoxDecoration(color: neu.background),
        child: CustomPaint(
          painter: _AmbientPainter(
            first: neu.accent.withValues(alpha: a),
            second: neu.accentAlt.withValues(alpha: a * 0.8),
          ),
          child: child,
        ),
      ),
    );
  }
}

class _AmbientPainter extends CustomPainter {
  const _AmbientPainter({required this.first, required this.second});
  final Color first;
  final Color second;

  @override
  void paint(Canvas canvas, Size size) {
    void glow(Offset c, double r, Color color) {
      canvas.drawCircle(
        c,
        r,
        Paint()
          ..shader = RadialGradient(colors: [color, color.withValues(alpha: 0)])
              .createShader(Rect.fromCircle(center: c, radius: r)),
      );
    }

    final s = size.longestSide;
    glow(Offset(size.width * 0.85, -size.height * 0.05), s * 0.55, first);
    glow(Offset(size.width * 0.1, size.height * 0.95), s * 0.5, second);
  }

  @override
  bool shouldRepaint(_AmbientPainter old) => old.first != first || old.second != second;
}
