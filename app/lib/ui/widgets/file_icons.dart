import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../models/file_kind.dart';
import '../theme/neu_theme.dart';

/// A document icon in the style of a desktop file manager: a page with a
/// folded corner, tinted by file type, with the extension printed on it.
class FileTypeIcon extends StatelessWidget {
  const FileTypeIcon({super.key, required this.filename, this.size = 52});

  final String filename;
  final double size;

  @override
  Widget build(BuildContext context) {
    final kind = FileKind.fromFilename(filename);
    final ext = fileExtension(filename).toUpperCase();
    final label = ext.isEmpty ? 'FILE' : (ext.length > 4 ? ext.substring(0, 4) : ext);
    final neu = context.neu;
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _PagePainter(color: kind.color, dark: neu.isDark),
        child: Padding(
          padding: EdgeInsets.fromLTRB(size * 0.2, size * 0.30, size * 0.2, size * 0.12),
          child: Column(children: [
            Expanded(
              child: Icon(kind.icon, size: size * 0.32, color: kind.color),
            ),
            Container(
              padding: EdgeInsets.symmetric(horizontal: size * 0.06, vertical: size * 0.02),
              decoration: BoxDecoration(
                color: kind.color,
                borderRadius: BorderRadius.circular(size * 0.06),
              ),
              child: Text(
                label,
                maxLines: 1,
                style: TextStyle(
                  color: Colors.white,
                  fontSize: size * 0.15,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.3,
                  height: 1.15,
                ),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

class _PagePainter extends CustomPainter {
  _PagePainter({required this.color, required this.dark});

  final Color color;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width * 0.78;
    final h = size.height * 0.96;
    final left = (size.width - w) / 2;
    final top = (size.height - h) / 2;
    final fold = w * 0.3;
    final r = w * 0.1;

    final page = Path()
      ..moveTo(left + r, top)
      ..lineTo(left + w - fold, top)
      ..lineTo(left + w, top + fold)
      ..lineTo(left + w, top + h - r)
      ..quadraticBezierTo(left + w, top + h, left + w - r, top + h)
      ..lineTo(left + r, top + h)
      ..quadraticBezierTo(left, top + h, left, top + h - r)
      ..lineTo(left, top + r)
      ..quadraticBezierTo(left, top, left + r, top)
      ..close();

    canvas.drawShadow(page, Colors.black.withValues(alpha: 0.5), 1.5, false);
    canvas.drawPath(
      page,
      Paint()..color = dark ? const Color(0xFF2B3039) : Colors.white,
    );
    canvas.drawPath(
      page,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = color.withValues(alpha: 0.25),
    );

    final corner = Path()
      ..moveTo(left + w - fold, top)
      ..lineTo(left + w - fold, top + fold - r * 0.6)
      ..quadraticBezierTo(left + w - fold, top + fold, left + w - fold + r * 0.6, top + fold)
      ..lineTo(left + w, top + fold)
      ..close();
    canvas.drawPath(corner, Paint()..color = color.withValues(alpha: dark ? 0.45 : 0.28));
  }

  @override
  bool shouldRepaint(_PagePainter old) => old.color != color || old.dark != dark;
}

/// A folder icon (tab + body) tinted per category, like Finder or Files.
class FolderIcon extends StatelessWidget {
  const FolderIcon({super.key, required this.color, this.glyph, this.size = 56});

  final Color color;
  final IconData? glyph;
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: size,
        height: size * 0.82,
        child: CustomPaint(
          painter: _FolderPainter(color),
          child: glyph == null
              ? null
              : Padding(
                  padding: EdgeInsets.only(top: size * 0.2),
                  child: Center(
                    child: Icon(glyph, size: size * 0.32, color: Colors.white.withValues(alpha: 0.95)),
                  ),
                ),
        ),
      );
}

class _FolderPainter extends CustomPainter {
  _FolderPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final r = w * 0.08;
    final back = HSLColor.fromColor(color);
    final backColor = back.withLightness((back.lightness * 0.8).clamp(0.0, 1.0)).toColor();

    // Back with the tab.
    final tab = Path()
      ..moveTo(0, r)
      ..quadraticBezierTo(0, 0, r, 0)
      ..lineTo(w * 0.36, 0)
      ..quadraticBezierTo(w * 0.40, 0, w * 0.43, h * 0.06)
      ..lineTo(w * 0.47, h * 0.12)
      ..lineTo(w - r, h * 0.12)
      ..quadraticBezierTo(w, h * 0.12, w, h * 0.12 + r)
      ..lineTo(w, h - r)
      ..lineTo(0, h - r)
      ..close();
    canvas.drawPath(tab, Paint()..color = backColor);

    // Front panel.
    final front = RRect.fromRectAndRadius(
      Rect.fromLTWH(0, h * 0.24, w, h * 0.76),
      Radius.circular(r),
    );
    canvas.drawRRect(
      front.shift(const Offset(0, 1.5)),
      Paint()
        ..color = Colors.black.withValues(alpha: 0.12)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2),
    );
    canvas.drawRRect(front, Paint()..color = color);
    // Thin highlight along the top edge.
    canvas.drawLine(
      Offset(r, h * 0.24 + 1),
      Offset(w - r, h * 0.24 + 1),
      Paint()
        ..color = Colors.white.withValues(alpha: 0.35)
        ..strokeWidth = 1,
    );
  }

  @override
  bool shouldRepaint(_FolderPainter old) => old.color != color;
}
