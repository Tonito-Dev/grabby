import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/accent_engine.dart';
import '../theme/neu_theme.dart';
import 'neu.dart';

/// Preset swatches plus a custom hue, feeding the theme engine one seed.
class AccentPicker extends StatefulWidget {
  const AccentPicker({super.key, required this.value, required this.onChanged});

  final Color value;
  final ValueChanged<Color> onChanged;

  @override
  State<AccentPicker> createState() => _AccentPickerState();
}

class _AccentPickerState extends State<AccentPicker> {
  late bool _custom = AccentPreset.match(widget.value) == null;

  static Color _fromHue(double hue) => HSLColor.fromAHSL(1, hue, 0.72, 0.40).toColor();

  void _pick(Color c) {
    HapticFeedback.selectionClick();
    widget.onChanged(c);
  }

  @override
  Widget build(BuildContext context) {
    final neu = context.neu;
    final brightness = neu.isDark ? Brightness.dark : Brightness.light;
    final selected = AccentPreset.match(widget.value);

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final p in AccentPreset.values)
          _Swatch(
            color: AccentPalette.from(p.seed, brightness).accent,
            check: AccentPalette.from(p.seed, brightness).onAccent,
            selected: !_custom && selected == p,
            tooltip: p.label,
            onTap: () {
              setState(() => _custom = false);
              _pick(p.seed);
            },
          ),
        _Swatch(
          tooltip: 'Custom',
          selected: _custom,
          color: AccentPalette.from(widget.value, brightness).accent,
          check: AccentPalette.from(widget.value, brightness).onAccent,
          rainbow: true,
          onTap: () {
            setState(() => _custom = true);
            if (selected != null) _pick(_fromHue(HSLColor.fromColor(widget.value).hue));
          },
        ),
      ]),
      AnimatedSize(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        child: !_custom
            ? const SizedBox(width: double.infinity)
            : Padding(
                padding: const EdgeInsets.only(top: 18),
                child: _HueSlider(
                  hue: HSLColor.fromColor(widget.value).hue,
                  onChanged: (h) => widget.onChanged(_fromHue(h)),
                ),
              ),
      ),
    ]);
  }
}

class _Swatch extends StatelessWidget {
  const _Swatch({
    required this.color,
    required this.check,
    required this.selected,
    required this.tooltip,
    required this.onTap,
    this.rainbow = false,
  });

  final Color color;
  final Color check;
  final bool selected;
  final String tooltip;
  final VoidCallback onTap;
  final bool rainbow;

  static const _hues = [
    Color(0xFFE5484D), Color(0xFFE38A00), Color(0xFF30A46C), Color(0xFF12A594),
    Color(0xFF0090FF), Color(0xFF8E4EC6), Color(0xFFE5484D),
  ];

  @override
  Widget build(BuildContext context) {
    final neu = context.neu;
    return Tooltip(
      message: tooltip,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: selected ? color : Colors.transparent, width: 2),
            ),
            child: Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: rainbow && !selected ? null : color,
                gradient: rainbow && !selected ? const SweepGradient(colors: _hues) : null,
              ),
              child: selected
                  ? Icon(Icons.check_rounded, size: 18, color: check)
                  : rainbow
                      ? Center(
                          child: Container(
                            width: 10,
                            height: 10,
                            decoration: BoxDecoration(shape: BoxShape.circle, color: neu.background),
                          ),
                        )
                      : null,
            ),
          ),
        ),
      ),
    );
  }
}

class _HueSlider extends StatelessWidget {
  const _HueSlider({required this.hue, required this.onChanged});
  final double hue;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final neu = context.neu;
    return LayoutBuilder(builder: (context, c) {
      const thumb = 26.0;
      final w = c.maxWidth;
      void update(double dx) => onChanged(((dx - thumb / 2) / (w - thumb)).clamp(0.0, 1.0) * 359);
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (d) => update(d.localPosition.dx),
        onHorizontalDragUpdate: (d) => update(d.localPosition.dx),
        child: SizedBox(
          height: thumb + 6,
          child: Stack(alignment: Alignment.centerLeft, children: [
            Neu(
              inset: true,
              radius: 8,
              depth: 0.6,
              padding: const EdgeInsets.all(3),
              child: Container(
                height: 10,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(5),
                  gradient: LinearGradient(colors: [
                    for (var h = 0; h <= 360; h += 60) HSLColor.fromAHSL(1, h % 360, 0.72, 0.45).toColor(),
                  ]),
                ),
              ),
            ),
            Positioned(
              left: (hue / 359) * (w - thumb),
              child: Container(
                width: thumb,
                height: thumb,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: HSLColor.fromAHSL(1, hue, 0.72, 0.45).toColor(),
                  border: Border.all(color: Colors.white, width: 3),
                  boxShadow: [BoxShadow(color: neu.shadowDark, blurRadius: 6, offset: const Offset(0, 2))],
                ),
              ),
            ),
          ]),
        ),
      );
    });
  }
}
