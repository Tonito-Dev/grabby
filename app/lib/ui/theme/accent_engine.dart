import 'package:material_ui/material_ui.dart';

/// Hand-tuned starting colours offered in Settings. Any other colour works
/// too: [AccentPalette.from] derives everything from a single seed.
enum AccentPreset {
  teal('Teal', Color(0xFF0E9F8A)),
  ocean('Ocean', Color(0xFF1E7FD8)),
  indigo('Indigo', Color(0xFF4F5BD5)),
  violet('Violet', Color(0xFF7A4DE0)),
  rose('Rose', Color(0xFFE0457B)),
  coral('Coral', Color(0xFFE8673C)),
  amber('Amber', Color(0xFFD08C00)),
  forest('Forest', Color(0xFF2E9D4F)),
  graphite('Graphite', Color(0xFF3A4352));

  const AccentPreset(this.label, this.seed);
  final String label;
  final Color seed;

  static AccentPreset? match(Color c) {
    for (final p in values) {
      if (p.seed.toARGB32() == c.toARGB32()) return p;
    }
    return null;
  }
}

/// Every accent-dependent colour for one brightness, generated from a seed.
///
/// Light mode keeps the accent dark enough to carry white text; dark mode
/// lifts it so it glows against the charcoal background. Text on the accent
/// is picked by contrast, so pale seeds (amber, mint) get dark text.
@immutable
class AccentPalette {
  const AccentPalette({
    required this.accent,
    required this.accentAlt,
    required this.onAccent,
  });

  final Color accent;
  final Color accentAlt;
  final Color onAccent;

  factory AccentPalette.from(Color seed, Brightness brightness) {
    final hsl = HSLColor.fromColor(seed);
    final dark = brightness == Brightness.dark;

    HSLColor tone(double lMin, double lMax, {double sMin = 0}) => hsl
        .withLightness(hsl.lightness.clamp(lMin, lMax))
        .withSaturation(hsl.saturation < 0.08 ? hsl.saturation : hsl.saturation.clamp(sMin, 0.9));

    final t = dark ? tone(0.60, 0.70, sMin: 0.55) : tone(0.30, 0.46, sMin: 0.45);
    final accent = t.toColor();
    final accentAlt = t.withHue((t.hue + 28) % 360).toColor();

    final darkText = HSLColor.fromAHSL(1, hsl.hue, 0.55, 0.09).toColor();
    final onAccent = _contrast(Colors.white, accent) >= 3.0 ? Colors.white : darkText;

    return AccentPalette(
      accent: accent,
      accentAlt: accentAlt,
      onAccent: onAccent,
    );
  }

  static double _contrast(Color a, Color b) {
    final la = a.computeLuminance(), lb = b.computeLuminance();
    final hi = la > lb ? la : lb, lo = la > lb ? lb : la;
    return (hi + 0.05) / (lo + 0.05);
  }
}
