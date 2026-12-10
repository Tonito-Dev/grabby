// Renders grabby's transparent PNG brand kit and the app icons from
// GrabbyMarkPainter, so every logo matches the in-app mark.
//   flutter test tool/render_icons_test.dart
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:grabby/ui/widgets/brand.dart';
import 'package:material_ui/material_ui.dart';

const _teal = Color(0xFF0E9F8A);
const _mint = Color(0xFF36E2C8);
const _ink = Color(0xFF13202A);
const _white = Color(0xFFFFFFFF);

/// Colourways: G, badge, faint lines, wordmark.
const _ways = <String, (Color, Color, Color, Color)>{
  '': (_teal, _ink, Color(0xFFB4BDCB), _ink), // light backgrounds
  '-on-dark': (_mint, _white, Color(0x66FFFFFF), _white), // dark backgrounds
  '-teal': (_teal, _teal, Color(0x800E9F8A), _teal), // one colour, any background
  '-white': (_white, _white, Color(0x80FFFFFF), _white),
  '-black': (_ink, _ink, Color(0x8013202A), _ink),
};

Future<void> _save(String path, ui.Picture picture, int w, int h) async {
  final image = await picture.toImage(w, h);
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  File(path)
    ..createSync(recursive: true)
    ..writeAsBytesSync(bytes!.buffer.asUint8List());
}

Future<void> _mark(String path, int size, (Color, Color, Color, Color) c,
    {Color? background, double inset = 0}) async {
  final rec = ui.PictureRecorder();
  final canvas = Canvas(rec);
  final s = size.toDouble();
  if (background != null) canvas.drawRect(Offset.zero & Size.square(s), Paint()..color = background);
  canvas.translate(s * inset, s * inset);
  GrabbyMarkPainter(letter: c.$1, badge: c.$2, trail: c.$3).paint(canvas, Size.square(s * (1 - inset * 2)));
  await _save(path, rec.endRecording(), size, size);
}

/// Mark plus the "grabby" wordmark, side by side.
Future<void> _lockup(String path, (Color, Color, Color, Color) c) async {
  const h = 400.0, mark = 400.0, text = 196.0;
  final pb = ui.ParagraphBuilder(ui.ParagraphStyle(fontFamily: 'Geist'))
    ..pushStyle(ui.TextStyle(
      color: c.$4,
      fontFamily: 'Geist',
      fontSize: text,
      fontWeight: FontWeight.w600,
      letterSpacing: -text * 0.045,
    ))
    ..addText('grabby');
  final para = pb.build()..layout(const ui.ParagraphConstraints(width: 2000));
  final w = (mark + mark * 0.12 + para.maxIntrinsicWidth + 20).ceil();
  final rec = ui.PictureRecorder();
  final canvas = Canvas(rec);
  GrabbyMarkPainter(letter: c.$1, badge: c.$2, trail: c.$3).paint(canvas, const Size.square(mark));
  canvas.drawParagraph(para, Offset(mark * 1.12, (h - para.height) / 2 - text * 0.06));
  await _save(path, rec.endRecording(), w, h.toInt());
}

void main() {
  test('render brand kit and icons', () async {
    final font = FontLoader('Geist')
      ..addFont(Future.value(ByteData.sublistView(File('assets/fonts/Geist-SemiBold.ttf').readAsBytesSync())));
    await font.load();

    for (final e in _ways.entries) {
      await _mark('../brand/grabby-mark${e.key}.png', 1024, e.value);
      await _lockup('../brand/grabby-logo${e.key}.png', e.value);
    }

    final colour = _ways['']!;
    final mono = _ways['-teal']!;
    // Desktop app icon and tray: one colour, so it reads on light and dark
    // docks, panels and taskbars alike.
    await _mark('assets/icon/app_icon.png', 1024, mono, inset: 0.06);
    await _mark('assets/images/tray.png', 64, mono);
    await _mark('assets/images/app_icon_256.png', 256, mono, inset: 0.04);
    // iOS needs an opaque icon; Android's adaptive icon gets the mark as its
    // foreground on a white background.
    await _mark('assets/icon/app_icon_full.png', 1024, colour, background: _white, inset: 0.14);
    await _mark('assets/icon/app_icon_fg.png', 1024, colour, inset: 0.24);
  });
}
