import 'dart:io' show Platform;

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoActivityIndicator;
import 'package:flutter/services.dart';
import 'package:iconsax_plus/iconsax_plus.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/platform.dart';
import '../theme/neu_theme.dart';
import 'glass.dart';
import 'neu.dart';

/// The app's primary action ("New download").
///
/// A soft raised pill in the app's surface colour, with the download arrow
/// in a small accent circle. Hovering raises it and the arrow dips as if to
/// download; pressing sinks it in.
class GrabButton extends StatefulWidget {
  const GrabButton({
    super.key,
    required this.onPressed,
    this.label = 'New download',
    this.trailing,
    this.showShortcut = false,
    this.expand = false,
    this.busy = false,
  }) : round = false;

  /// Icon-only circular version for the phone tab bar.
  const GrabButton.round({super.key, required this.onPressed})
      : label = 'New download',
        trailing = null,
        showShortcut = false,
        expand = false,
        busy = false,
        round = true;

  /// Null disables the button.
  final VoidCallback? onPressed;
  final String label;

  /// Quiet text after the label, such as the file size.
  final String? trailing;
  final bool showShortcut;
  final bool round;

  /// Fill the available width (sheet footers).
  final bool expand;

  /// Shows a spinner in the icon chip while work starts.
  final bool busy;

  @override
  State<GrabButton> createState() => _GrabButtonState();
}

class _GrabButtonState extends State<GrabButton> with SingleTickerProviderStateMixin {
  bool _hover = false;
  bool _down = false;

  // Runs only while hovered, so the idle button costs nothing.
  late final AnimationController _dip = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );

  @override
  void dispose() {
    _dip.dispose();
    super.dispose();
  }

  void _setHover(bool v) {
    if (_hover == v) return;
    setState(() {
      _hover = v;
      if (!v) _down = false;
    });
    if (v) {
      _dip.repeat();
    } else {
      _dip.animateTo(0, duration: const Duration(milliseconds: 150));
    }
  }

  void _setDown(bool v) {
    if (_down != v) setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) {
    final neu = context.neu;
    final on = neu.onAccent;
    final enabled = widget.onPressed != null && !widget.busy;
    final lifted = _hover && !_down;
    final radius = widget.round ? 100.0 : 17.0;

    final arrow = AnimatedBuilder(
      animation: _dip,
      builder: (context, child) {
        // One quick dip and settle per cycle, then a pause.
        final t = _dip.value;
        final y = t < 0.4
            ? Curves.easeInOut.transform(t / 0.4) * 2.5
            : 2.5 * (1 - Curves.easeOut.transform(((t - 0.4) / 0.35).clamp(0, 1)));
        return Transform.translate(offset: Offset(0, y), child: child);
      },
      child: Icon(
        IconsaxPlusBroken.arrow_down_1,
        size: widget.round ? 26 : 17,
        color: widget.round ? neu.accent : on,
      ),
    );

    // Clean and soft: the button is the same surface as the app, raised by
    // its shadows. The only colour is the small accent circle.
    final Widget content = widget.round
        ? arrow
        : Row(mainAxisSize: MainAxisSize.min, children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: neu.accent,
                boxShadow: [
                  BoxShadow(
                    color: neu.accent.withValues(alpha: lifted ? 0.35 : 0.22),
                    blurRadius: lifted ? 10 : 6,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              alignment: Alignment.center,
              child: widget.busy ? CupertinoActivityIndicator(color: on, radius: 8) : arrow,
            ),
            const SizedBox(width: 12),
            Flexible(
              child: Text(
                widget.label,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: neu.textPrimary,
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  letterSpacing: -0.25,
                ),
              ),
            ),
            if (widget.trailing != null) ...[
              const SizedBox(width: 8),
              Text(
                widget.trailing!,
                style: TextStyle(color: neu.textTertiary, fontSize: 14, fontWeight: FontWeight.w500),
              ),
            ],
            if (widget.showShortcut && Platforms.isDesktop) ...[
              const SizedBox(width: 12),
              _Kbd(color: neu.textSecondary),
            ],
          ]);

    final body = AnimatedContainer(
      duration: const Duration(milliseconds: 160),
      curve: Curves.easeOutCubic,
      width: widget.round ? 58 : (widget.expand ? double.infinity : null),
      height: widget.round ? 58 : 52,
      padding: widget.round ? null : const EdgeInsets.fromLTRB(10, 0, 16, 0),
      decoration: BoxDecoration(
        color: _down ? glassWell(neu) : glassFill(neu),
        border: glassBorder(neu, well: _down),
        borderRadius: BorderRadius.circular(radius),
        boxShadow: neuShadows(neu, depth: _down ? 0.15 : (lifted ? 1.1 : 0.85)),
      ),
      child: Center(widthFactor: widget.round || widget.expand ? null : 1, child: content),
    );

    return Semantics(
      button: true,
      label: widget.label,
      child: Tooltip(
        message: widget.round || !Platforms.isDesktop ? widget.label : '',
        child: MouseRegion(
          cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
          onEnter: (_) => enabled ? _setHover(true) : null,
          onExit: (_) => _setHover(false),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: enabled ? (_) => _setDown(true) : null,
            onTapCancel: enabled ? () => _setDown(false) : null,
            onTapUp: enabled
                ? (_) {
                    _setDown(false);
                    HapticFeedback.lightImpact();
                    widget.onPressed!();
                  }
                : null,
            child: AnimatedScale(
              scale: _down ? 0.97 : 1,
              duration: const Duration(milliseconds: 110),
              child: AnimatedOpacity(
                opacity: widget.onPressed == null ? 0.5 : 1,
                duration: const Duration(milliseconds: 150),
                child: body,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Kbd extends StatelessWidget {
  const _Kbd({required this.color});
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withValues(alpha: 0.18), width: 0.8),
      ),
      child: Text(
        Platform.isMacOS ? '⌘N' : 'Ctrl N',
        style: TextStyle(
          color: color.withValues(alpha: 0.85),
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.2,
        ),
      ),
    );
  }
}
