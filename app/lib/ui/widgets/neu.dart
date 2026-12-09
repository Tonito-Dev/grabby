import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/neu_theme.dart';

/// Raised neumorphic shadows: light from the top-left, dark to bottom-right.
List<BoxShadow> neuShadows(NeuTheme neu, {double depth = 1}) {
  if (depth <= 0) return const [];
  // Kept soft on purpose: a hint of depth, not a heavy embossed look.
  final d = 4.0 * depth;
  return [
    BoxShadow(
      color: neu.shadowDark.withValues(alpha: neu.isDark ? 0.8 : 0.55),
      offset: Offset(d, d),
      blurRadius: d * 2.5,
    ),
    BoxShadow(
      color: neu.shadowLight.withValues(alpha: neu.isDark ? 0.5 : 0.9),
      offset: Offset(-d * 0.8, -d * 0.8),
      blurRadius: d * 2.5,
    ),
  ];
}

/// A soft surface that is either raised ([inset] false) or pressed in.
class Neu extends StatelessWidget {
  const Neu({
    super.key,
    this.child,
    this.radius = 22,
    this.padding,
    this.margin,
    this.depth = 1,
    this.inset = false,
    this.color,
    this.gradient,
    this.width,
    this.height,
    this.circle = false,
  });

  final Widget? child;
  final double radius;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final double depth;
  final bool inset;
  final Color? color;
  final Gradient? gradient;
  final double? width;
  final double? height;
  final bool circle;

  @override
  Widget build(BuildContext context) {
    final neu = context.neu;
    final shape = circle ? BoxShape.circle : BoxShape.rectangle;
    final borderRadius = circle ? null : BorderRadius.circular(radius);
    Widget content = Padding(padding: padding ?? EdgeInsets.zero, child: child);

    if (inset) {
      content = CustomPaint(
        painter: _InsetShadowPainter(neu: neu, radius: circle ? null : radius, depth: depth),
        child: content,
      );
      return Container(
        width: width,
        height: height,
        margin: margin,
        decoration: BoxDecoration(
          shape: shape,
          borderRadius: borderRadius,
          color: color ?? neu.surface,
          gradient: gradient,
        ),
        child: circle
            ? ClipOval(child: content)
            : ClipRRect(borderRadius: borderRadius!, child: content),
      );
    }

    return Container(
      width: width,
      height: height,
      margin: margin,
      decoration: BoxDecoration(
        shape: shape,
        borderRadius: borderRadius,
        color: gradient == null ? (color ?? neu.surface) : null,
        gradient: gradient,
        boxShadow: neuShadows(neu, depth: depth),
      ),
      child: content,
    );
  }
}

/// Paints inner shadows so a surface looks pressed into the background.
class _InsetShadowPainter extends CustomPainter {
  _InsetShadowPainter({required this.neu, required this.radius, required this.depth});

  final NeuTheme neu;
  final double? radius;
  final double depth;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final shape = radius == null
        ? (Path()..addOval(rect))
        : (Path()..addRRect(RRect.fromRectAndRadius(rect, Radius.circular(radius!))));
    final d = 4.0 * depth;
    canvas.save();
    canvas.clipPath(shape);
    void shadow(Color color, Offset offset) {
      final outer = Path()
        ..fillType = PathFillType.evenOdd
        ..addRect(rect.inflate(d * 4))
        ..addPath(shape, offset);
      canvas.drawPath(
        outer,
        Paint()
          ..color = color
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, d * 1.2),
      );
    }

    shadow(neu.shadowDark.withValues(alpha: neu.isDark ? 0.95 : 0.8), Offset(d, d));
    shadow(neu.shadowLight.withValues(alpha: neu.isDark ? 0.6 : 1), Offset(-d, -d));
    canvas.restore();
  }

  @override
  bool shouldRepaint(_InsetShadowPainter old) =>
      old.neu != neu || old.radius != radius || old.depth != depth;
}

/// A neumorphic button that sinks when pressed, with a light haptic tap.
class NeuButton extends StatefulWidget {
  const NeuButton({
    super.key,
    required this.child,
    this.onPressed,
    this.radius = 18,
    this.padding = const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
    this.circle = false,
    this.accent = false,
    this.width,
    this.height,
    this.tooltip,
    this.depth = 1,
    this.selected = false,
  });

  final Widget child;
  final VoidCallback? onPressed;
  final double radius;
  final EdgeInsetsGeometry padding;
  final bool circle;

  /// Filled with the accent gradient (primary call to action).
  final bool accent;
  final double? width;
  final double? height;
  final String? tooltip;
  final double depth;

  /// Shown pressed in, for toggles and selected options.
  final bool selected;

  @override
  State<NeuButton> createState() => _NeuButtonState();
}

class _NeuButtonState extends State<NeuButton> {
  bool _down = false;
  bool _hover = false;

  void _set(bool down) {
    if (_down != down) setState(() => _down = down);
  }

  @override
  Widget build(BuildContext context) {
    final neu = context.neu;
    final enabled = widget.onPressed != null;
    final pressed = _down || widget.selected;
    final depth = !enabled ? 0.4 : (pressed ? 0.0 : (_hover ? widget.depth * 1.15 : widget.depth));

    Widget body = AnimatedContainer(
      duration: const Duration(milliseconds: 140),
      curve: Curves.easeOut,
      width: widget.width,
      height: widget.height,
      padding: widget.padding,
      decoration: BoxDecoration(
        shape: widget.circle ? BoxShape.circle : BoxShape.rectangle,
        borderRadius: widget.circle ? null : BorderRadius.circular(widget.radius),
        color: widget.accent
            ? (pressed ? Color.lerp(neu.accent, Colors.black, 0.08) : neu.accent)
            : (pressed ? _pressedColor(neu) : neu.surface),
        boxShadow: widget.accent
            ? [
                BoxShadow(
                  color: neu.accent.withValues(alpha: pressed ? 0.12 : 0.22),
                  blurRadius: pressed ? 4 : 10,
                  offset: Offset(0, pressed ? 1 : 4),
                ),
              ]
            : neuShadows(neu, depth: depth),
      ),
      child: IconTheme.merge(
        data: IconThemeData(
          color: widget.accent
              ? neu.onAccent
              : (widget.selected ? neu.accent : neu.textSecondary),
        ),
        child: DefaultTextStyle.merge(
          style: TextStyle(
            color: widget.accent ? neu.onAccent : neu.textPrimary,
            fontWeight: FontWeight.w600,
            fontSize: 15,
            letterSpacing: -0.2,
          ),
          child: Center(widthFactor: 1, heightFactor: 1, child: widget.child),
        ),
      ),
    );

    body = AnimatedScale(
      scale: _down ? 0.96 : 1,
      duration: const Duration(milliseconds: 120),
      child: AnimatedOpacity(
        opacity: enabled ? 1 : 0.45,
        duration: const Duration(milliseconds: 150),
        child: body,
      ),
    );

    body = MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() {
        _hover = false;
        _down = false;
      }),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: enabled ? (_) => _set(true) : null,
        onTapUp: enabled ? (_) => _set(false) : null,
        onTapCancel: enabled ? () => _set(false) : null,
        onTap: enabled
            ? () {
                HapticFeedback.lightImpact();
                widget.onPressed!();
              }
            : null,
        child: body,
      ),
    );

    body = Semantics(button: true, enabled: enabled, label: widget.tooltip, child: body);
    if (widget.tooltip != null) body = Tooltip(message: widget.tooltip!, child: body);
    return body;
  }

  Color _pressedColor(NeuTheme neu) =>
      Color.lerp(neu.surface, neu.shadowDark, neu.isDark ? 0.35 : 0.18)!;
}

/// Round icon button in the neumorphic style.
class NeuIconButton extends StatelessWidget {
  const NeuIconButton({
    super.key,
    required this.icon,
    this.onPressed,
    this.size = 42,
    this.iconSize = 20,
    this.tooltip,
    this.color,
    this.accent = false,
    this.selected = false,
  });

  final IconData icon;
  final VoidCallback? onPressed;
  final double size;
  final double iconSize;
  final String? tooltip;
  final Color? color;
  final bool accent;
  final bool selected;

  @override
  Widget build(BuildContext context) => NeuButton(
        onPressed: onPressed,
        circle: true,
        accent: accent,
        selected: selected,
        depth: 0.8,
        width: size,
        height: size,
        padding: EdgeInsets.zero,
        tooltip: tooltip,
        child: Icon(icon, size: iconSize, color: color),
      );
}

/// A progress bar pressed into the surface with a glowing gradient fill.
class NeuProgressBar extends StatelessWidget {
  const NeuProgressBar({
    super.key,
    required this.value,
    this.height = 8,
    this.color,
    this.indeterminate = false,
  });

  final double value;
  final double height;
  final Color? color;
  final bool indeterminate;

  @override
  Widget build(BuildContext context) {
    final neu = context.neu;
    final gradient = color == null
        ? neu.accentGradient
        : LinearGradient(colors: [color!, color!.withValues(alpha: 0.75)]);
    return Neu(
      inset: true,
      depth: 0.5,
      radius: height,
      height: height,
      child: LayoutBuilder(builder: (context, c) {
        if (indeterminate) return _Indeterminate(gradient: gradient, height: height);
        return Align(
          alignment: Alignment.centerLeft,
          child: TweenAnimationBuilder<double>(
            tween: Tween(end: value.clamp(0, 1)),
            duration: const Duration(milliseconds: 450),
            curve: Curves.easeOutCubic,
            builder: (context, v, _) => Container(
              width: c.maxWidth * v,
              decoration: BoxDecoration(
                gradient: gradient,
                borderRadius: BorderRadius.circular(height),
              ),
            ),
          ),
        );
      }),
    );
  }
}

class _Indeterminate extends StatefulWidget {
  const _Indeterminate({required this.gradient, required this.height});
  final Gradient gradient;
  final double height;

  @override
  State<_Indeterminate> createState() => _IndeterminateState();
}

class _IndeterminateState extends State<_Indeterminate> with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1400))..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, box) => AnimatedBuilder(
          animation: _c,
          builder: (context, _) {
            final w = box.maxWidth * 0.32;
            final x = (box.maxWidth + w) * Curves.easeInOut.transform(_c.value) - w;
            return Stack(children: [
              Positioned(
                left: x,
                width: w,
                top: 0,
                bottom: 0,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: widget.gradient,
                    borderRadius: BorderRadius.circular(widget.height),
                  ),
                ),
              ),
            ]);
          },
        ),
      );
}

/// iOS-style switch built from neumorphic parts.
class NeuSwitch extends StatelessWidget {
  const NeuSwitch({super.key, required this.value, required this.onChanged});

  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final neu = context.neu;
    return Semantics(
      toggled: value,
      child: GestureDetector(
        onTap: onChanged == null
            ? null
            : () {
                HapticFeedback.selectionClick();
                onChanged!(!value);
              },
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: SizedBox(
            width: 54,
            height: 32,
            child: Stack(children: [
              Positioned.fill(
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 220),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(20),
                    gradient: value ? neu.accentGradient : null,
                    color: value ? null : neu.surface,
                  ),
                  child: value
                      ? null
                      : const Neu(inset: true, radius: 20, depth: 0.6),
                ),
              ),
              AnimatedAlign(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutBack,
                alignment: value ? Alignment.centerRight : Alignment.centerLeft,
                child: Padding(
                  padding: const EdgeInsets.all(3),
                  child: Container(
                    width: 26,
                    height: 26,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: value ? Colors.white : neu.surface,
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: neu.isDark ? 0.45 : 0.18),
                          blurRadius: 6,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

/// A sliding segmented control (iOS style) with a raised thumb.
class NeuSegmented<T> extends StatelessWidget {
  const NeuSegmented({
    super.key,
    required this.segments,
    required this.value,
    required this.onChanged,
    this.height = 44,
  });

  final Map<T, String> segments;
  final T value;
  final ValueChanged<T> onChanged;
  final double height;

  @override
  Widget build(BuildContext context) {
    final neu = context.neu;
    final keys = segments.keys.toList();
    final index = keys.indexOf(value).clamp(0, keys.length - 1);
    return Neu(
      inset: true,
      depth: 0.7,
      radius: 16,
      height: height,
      padding: const EdgeInsets.all(4),
      child: LayoutBuilder(builder: (context, c) {
        final w = c.maxWidth / keys.length;
        return Stack(children: [
          AnimatedPositioned(
            duration: const Duration(milliseconds: 260),
            curve: Curves.easeOutCubic,
            left: w * index,
            width: w,
            top: 0,
            bottom: 0,
            child: Container(
              decoration: BoxDecoration(
                color: neu.surface,
                borderRadius: BorderRadius.circular(12),
                boxShadow: neuShadows(neu, depth: 0.45),
              ),
            ),
          ),
          Row(children: [
            for (final k in keys)
              Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    if (k != value) HapticFeedback.selectionClick();
                    onChanged(k);
                  },
                  child: MouseRegion(
                    cursor: SystemMouseCursors.click,
                    child: Center(
                      child: AnimatedDefaultTextStyle(
                        duration: const Duration(milliseconds: 200),
                        style: TextStyle(
                          fontFamily: 'Geist',
                          fontSize: 13.5,
                          letterSpacing: -0.2,
                          fontWeight: k == value ? FontWeight.w600 : FontWeight.w500,
                          color: k == value ? neu.textPrimary : neu.textTertiary,
                        ),
                        child: Text(segments[k]!, maxLines: 1, overflow: TextOverflow.fade, softWrap: false),
                      ),
                    ),
                  ),
                ),
              ),
          ]),
        ]);
      }),
    );
  }
}

/// A text field pressed into the surface.
class NeuTextField extends StatelessWidget {
  const NeuTextField({
    super.key,
    this.controller,
    this.focusNode,
    this.hint,
    this.prefix,
    this.suffix,
    this.onSubmitted,
    this.onChanged,
    this.autofocus = false,
    this.keyboardType,
    this.textInputAction,
    this.height = 54,
  });

  final TextEditingController? controller;
  final FocusNode? focusNode;
  final String? hint;
  final Widget? prefix;
  final Widget? suffix;
  final ValueChanged<String>? onSubmitted;
  final ValueChanged<String>? onChanged;
  final bool autofocus;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final double height;

  @override
  Widget build(BuildContext context) {
    final neu = context.neu;
    return Neu(
      inset: true,
      depth: 0.8,
      radius: 18,
      height: height,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Row(children: [
        if (prefix != null) ...[prefix!, const SizedBox(width: 10)],
        Expanded(
          child: TextField(
            controller: controller,
            focusNode: focusNode,
            autofocus: autofocus,
            onSubmitted: onSubmitted,
            onChanged: onChanged,
            keyboardType: keyboardType,
            textInputAction: textInputAction,
            style: TextStyle(fontSize: 15, color: neu.textPrimary, letterSpacing: -0.2),
            decoration: InputDecoration(
              isCollapsed: true,
              border: InputBorder.none,
              hintText: hint,
              hintStyle: TextStyle(color: neu.textTertiary, fontSize: 15, letterSpacing: -0.2),
            ),
          ),
        ),
        if (suffix != null) ...[const SizedBox(width: 8), suffix!],
      ]),
    );
  }
}

/// A small rounded square holding an icon in a tinted colour.
class IconBadge extends StatelessWidget {
  const IconBadge({
    super.key,
    required this.icon,
    required this.color,
    this.size = 34,
    this.iconSize,
    this.radius,
  });

  final IconData icon;
  final Color color;
  final double size;
  final double? iconSize;
  final double? radius;

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(radius ?? size * 0.3),
          gradient: LinearGradient(
            colors: [color.withValues(alpha: 0.22), color.withValues(alpha: 0.12)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
        ),
        child: Icon(icon, color: color, size: iconSize ?? size * 0.52),
      );
}
