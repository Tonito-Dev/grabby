import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoPageTransitionsBuilder;
import 'package:material_ui/material_ui.dart';

import 'accent_engine.dart';

/// Colours and shadows for the soft (neumorphic) look.
///
/// Neumorphism needs surfaces that share the background colour and get their
/// shape from a light shadow on one side and a dark one on the other.
@immutable
class NeuTheme extends ThemeExtension<NeuTheme> {
  const NeuTheme({
    required this.background,
    required this.surface,
    required this.shadowDark,
    required this.shadowLight,
    required this.textPrimary,
    required this.textSecondary,
    required this.textTertiary,
    required this.accent,
    required this.accentAlt,
    required this.onAccent,
    required this.success,
    required this.warning,
    required this.danger,
    required this.isDark,
  });

  final Color background;
  final Color surface;
  final Color shadowDark;
  final Color shadowLight;
  final Color textPrimary;
  final Color textSecondary;
  final Color textTertiary;
  final Color accent;
  final Color accentAlt;

  /// Text and icons drawn on the accent gradient.
  final Color onAccent;
  final Color success;
  final Color warning;
  final Color danger;
  final bool isDark;

  /// Accent fill. Kept as a (flat) gradient so painters can share code.
  LinearGradient get accentGradient => LinearGradient(colors: [accent, accent]);

  static const light = NeuTheme(
    background: Color(0xFFE8ECF2),
    surface: Color(0xFFE8ECF2),
    shadowDark: Color(0xFFC3CAD6),
    shadowLight: Color(0xFFFFFFFF),
    textPrimary: Color(0xFF1C2230),
    textSecondary: Color(0xFF5F6878),
    textTertiary: Color(0xFF9AA2B1),
    accent: Color(0xFF0E9F8A),
    accentAlt: Color(0xFF127FBF),
    onAccent: Color(0xFFFFFFFF),
    success: Color(0xFF1FB97A),
    warning: Color(0xFFF2A33A),
    danger: Color(0xFFF0506E),
    isDark: false,
  );

  static const dark = NeuTheme(
    background: Color(0xFF1F232A),
    surface: Color(0xFF1F232A),
    shadowDark: Color(0xFF14171B),
    shadowLight: Color(0xFF2A2F38),
    textPrimary: Color(0xFFEDF0F5),
    textSecondary: Color(0xFFA3ABB9),
    textTertiary: Color(0xFF6B7383),
    accent: Color(0xFF36E2C8),
    accentAlt: Color(0xFF33B5F2),
    onAccent: Color(0xFF062421),
    success: Color(0xFF34D399),
    warning: Color(0xFFFBBF24),
    danger: Color(0xFFFB7185),
    isDark: true,
  );

  /// The base look for [brightness] with accents generated from [seed].
  factory NeuTheme.fromSeed(Brightness brightness, Color seed) {
    final base = brightness == Brightness.dark ? dark : light;
    final p = AccentPalette.from(seed, brightness);
    return base.copyWith(accent: p.accent, accentAlt: p.accentAlt, onAccent: p.onAccent);
  }

  @override
  NeuTheme copyWith({Color? accent, Color? accentAlt, Color? onAccent}) => NeuTheme(
        background: background,
        surface: surface,
        shadowDark: shadowDark,
        shadowLight: shadowLight,
        textPrimary: textPrimary,
        textSecondary: textSecondary,
        textTertiary: textTertiary,
        accent: accent ?? this.accent,
        accentAlt: accentAlt ?? this.accentAlt,
        onAccent: onAccent ?? this.onAccent,
        success: success,
        warning: warning,
        danger: danger,
        isDark: isDark,
      );

  @override
  NeuTheme lerp(NeuTheme? other, double t) {
    if (other == null) return this;
    Color c(Color a, Color b) => Color.lerp(a, b, t)!;
    return NeuTheme(
      background: c(background, other.background),
      surface: c(surface, other.surface),
      shadowDark: c(shadowDark, other.shadowDark),
      shadowLight: c(shadowLight, other.shadowLight),
      textPrimary: c(textPrimary, other.textPrimary),
      textSecondary: c(textSecondary, other.textSecondary),
      textTertiary: c(textTertiary, other.textTertiary),
      accent: c(accent, other.accent),
      accentAlt: c(accentAlt, other.accentAlt),
      onAccent: c(onAccent, other.onAccent),
      success: c(success, other.success),
      warning: c(warning, other.warning),
      danger: c(danger, other.danger),
      isDark: t < 0.5 ? isDark : other.isDark,
    );
  }
}

extension NeuThemeContext on BuildContext {
  NeuTheme get neu => Theme.of(this).extension<NeuTheme>()!;
}

/// Builds the app's [ThemeData] for light or dark mode.
ThemeData buildTheme(Brightness brightness, {Color seed = const Color(0xFF0E9F8A)}) {
  final neu = NeuTheme.fromSeed(brightness, seed);
  final scheme = ColorScheme.fromSeed(
    seedColor: neu.accent,
    brightness: brightness,
  ).copyWith(
    primary: neu.accent,
    secondary: neu.accentAlt,
    surface: neu.background,
    error: neu.danger,
    onSurface: neu.textPrimary,
  );

  TextStyle t(double size, FontWeight w, Color c, {double ls = 0, double h = 1.3}) =>
      TextStyle(fontSize: size, fontWeight: w, color: c, letterSpacing: ls, height: h);

  final textTheme = TextTheme(
    displaySmall: t(34, FontWeight.w700, neu.textPrimary, ls: -1.0, h: 1.1),
    headlineMedium: t(28, FontWeight.w700, neu.textPrimary, ls: -0.8, h: 1.15),
    headlineSmall: t(22, FontWeight.w700, neu.textPrimary, ls: -0.5),
    titleLarge: t(19, FontWeight.w600, neu.textPrimary, ls: -0.4),
    titleMedium: t(16, FontWeight.w600, neu.textPrimary, ls: -0.2),
    titleSmall: t(14, FontWeight.w600, neu.textPrimary, ls: -0.1),
    bodyLarge: t(16, FontWeight.w400, neu.textPrimary, ls: -0.2),
    bodyMedium: t(14, FontWeight.w400, neu.textSecondary, ls: -0.1),
    bodySmall: t(12.5, FontWeight.w400, neu.textSecondary),
    labelLarge: t(15, FontWeight.w600, neu.textPrimary, ls: -0.1),
    labelMedium: t(13, FontWeight.w500, neu.textSecondary),
    labelSmall: t(11, FontWeight.w600, neu.textTertiary, ls: 0.6),
  );

  const cupertino = CupertinoPageTransitionsBuilder();
  // Sheets and dialogs: a lighter glass pane above the dimmed app.
  final sheet = neu.isDark ? const Color(0xFF262B33) : Color.lerp(neu.background, Colors.white, 0.6)!;
  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: scheme,
    fontFamily: 'Geist',
    textTheme: textTheme,
    scaffoldBackgroundColor: neu.background,
    canvasColor: neu.background,
    splashFactory: NoSplash.splashFactory,
    highlightColor: Colors.transparent,
    hoverColor: neu.accent.withValues(alpha: 0.04),
    extensions: [neu],
    iconTheme: IconThemeData(color: neu.textSecondary, size: 22),
    dividerTheme: DividerThemeData(color: neu.shadowDark.withValues(alpha: 0.5), thickness: 0.6),
    pageTransitionsTheme: const PageTransitionsTheme(builders: {
      TargetPlatform.android: cupertino,
      TargetPlatform.iOS: cupertino,
      TargetPlatform.macOS: cupertino,
      TargetPlatform.linux: cupertino,
      TargetPlatform.windows: cupertino,
    }),
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: neu.accent,
      selectionColor: neu.accent.withValues(alpha: 0.25),
      selectionHandleColor: neu.accent,
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: neu.isDark ? const Color(0xFF2C323C) : const Color(0xFF1C2230),
      contentTextStyle: t(14, FontWeight.w500, Colors.white),
      actionTextColor: neu.isDark ? neu.accent : NeuTheme.fromSeed(Brightness.dark, seed).accent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      elevation: 0,
    ),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(
        color: neu.isDark ? const Color(0xFF2C323C) : const Color(0xFF1C2230),
        borderRadius: BorderRadius.circular(8),
      ),
      textStyle: t(12, FontWeight.w500, Colors.white),
      waitDuration: const Duration(milliseconds: 500),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: sheet,
      modalBackgroundColor: sheet,
      elevation: 0,
      showDragHandle: false,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: sheet,
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),
      titleTextStyle: textTheme.titleLarge,
      contentTextStyle: textTheme.bodyMedium,
    ),
    scrollbarTheme: ScrollbarThemeData(
      thickness: const WidgetStatePropertyAll(5),
      radius: const Radius.circular(8),
      thumbColor: WidgetStatePropertyAll(neu.textTertiary.withValues(alpha: 0.4)),
    ),
  );
}
