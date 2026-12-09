// Renders the launcher, adaptive and tray icons from GrabbyMarkPainter so
// every icon matches the in-app mark exactly.
//   flutter test tool/render_icons_test.dart
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:grabby/ui/widgets/brand.dart';
import 'package:material_ui/material_ui.dart';


Future<void> _render(String path, int size,
    {Color? background, bool tile = true, double inset = 0}) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  final s = size.toDouble();
  if (background != null) canvas.drawRect(Offset.zero & Size.square(s), Paint()..color = background);
  canvas.translate(s * inset, s * inset);
  GrabbyMarkPainter(tile: kBrandTile, glyph: kBrandGlyph, arrow: kBrandArrow, tileVisible: tile)
      .paint(canvas, Size.square(s * (1 - inset * 2)));
  final image = await recorder.endRecording().toImage(size, size);
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  File(path)
    ..createSync(recursive: true)
    ..writeAsBytesSync(bytes!.buffer.asUint8List());
}

void main() {
  test('render icons', () async {
    // macOS / Windows / Linux: the tile with transparent corners, with the
    // usual margin so it sits at the same size as other dock icons.
    await _render('assets/icon/app_icon.png', 1024, inset: 0.09);
    // iOS and legacy Android: full-bleed square, the OS applies the mask.
    await _render('assets/icon/app_icon_full.png', 1024, background: kBrandTile, tile: false);
    // Android adaptive foreground: glyph only, inside the safe zone.
    await _render('assets/icon/app_icon_fg.png', 1024, tile: false, inset: 0.17);
    // Tray and window icon.
    await _render('assets/images/tray.png', 64, inset: 0.03);
    await _render('assets/images/app_icon_256.png', 256, inset: 0.06);
    // Preview sheet (not shipped).
    await _render('build/brand_preview_dark.png', 512, background: const Color(0xFFE8ECF2), inset: 0.15);
  });
}
