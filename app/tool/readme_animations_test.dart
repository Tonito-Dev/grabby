// Renders the animated GIFs in the README from the real screens.
//   flutter test tool/readme_animations_test.dart
// Output: ../docs/screenshots/lyrics-sync.gif and lyric-share.gif
//
// The song, artist and lyrics below are made up for the demo.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:grabby/services/music/lyric_video.dart';
import 'package:grabby/services/music/lyrics.dart';
import 'package:grabby/services/music/music_player.dart';
import 'package:grabby/services/music/track.dart';
import 'package:grabby/ui/theme/neu_theme.dart';
import 'package:grabby/ui/viewer/lyrics_view.dart';
// ignore: depend_on_referenced_packages
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

Future<void> _loadFonts() async {
  final manifest = jsonDecode(await rootBundle.loadString('FontManifest.json')) as List;
  for (final family in manifest.cast<Map<String, dynamic>>()) {
    final loader = FontLoader(family['family'] as String);
    for (final font in (family['fonts'] as List).cast<Map<String, dynamic>>()) {
      loader.addFont(rootBundle.load(font['asset'] as String));
    }
    await loader.load();
  }
}

/// A made-up album cover: soft colour blobs, like a sunset.
Future<Uint8List> _cover() async {
  const s = 600.0;
  final rec = ui.PictureRecorder();
  final c = Canvas(rec);
  c.drawRect(const Rect.fromLTWH(0, 0, s, s), Paint()..color = const Color(0xFF2A1B4A));
  void blob(Offset o, double r, Color col) => c.drawCircle(
      o,
      r,
      Paint()
        ..shader = ui.Gradient.radial(o, r, [col, col.withValues(alpha: 0)]));
  blob(const Offset(150, 140), 330, const Color(0xFFFF6A3D));
  blob(const Offset(470, 220), 300, const Color(0xFFE0337A));
  blob(const Offset(300, 520), 340, const Color(0xFF6A3DF0));
  blob(const Offset(520, 520), 200, const Color(0xFFFFB347));
  c.drawCircle(const Offset(300, 300), 90, Paint()..color = const Color(0xCCFFE2B8));
  final image = await rec.endRecording().toImage(s.toInt(), s.toInt());
  final png = await image.toByteData(format: ui.ImageByteFormat.png);
  return png!.buffer.asUint8List();
}

const _lines = [
  (0.0, 'City lights are humming low'),
  (3.2, 'Every window holds a glow'),
  (6.4, 'I keep your voice inside my head'),
  (9.6, 'Like a song we never said'),
  (12.8, ''),
  (14.0, 'Hold on, hold on to the night'),
  (17.2, 'We are running out of light'),
  (20.4, 'But I won\'t let this slip away'),
  (23.6, 'Stay with me until the day'),
  (26.8, 'Paper planes above the street'),
  (30.0, 'Every heartbeat on repeat'),
  (33.2, 'Hold on, hold on to the night'),
  (36.4, 'We are running out of light'),
];

/// Stands in for the music player: the test sets the position.
class _Player extends BaseAudioHandler implements MusicHandler {
  _Player(this.track) {
    mediaItem.add(track.toMediaItem());
    // Playing at speed 0: the play button shows pause, and the lyrics
    // follow only the position the test reports.
    playbackState.add(PlaybackState(playing: true, speed: 0, processingState: AudioProcessingState.ready));
  }

  final Track track;
  final _pos = StreamController<Duration>.broadcast();
  Duration _now = Duration.zero;

  void at(Duration d) {
    _now = d;
    _pos.add(d);
  }

  @override
  Stream<Duration> get position => _pos.stream;
  @override
  Duration get currentPosition => _now;
  @override
  Track? get current => track;

  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();
}

class _Gif {
  _Gif(this.width);
  final int width;
  final _frames = <img.Image>[];
  final _delays = <int>[];

  Future<void> grab(WidgetTester tester, GlobalKey key, {int centis = 8}) async {
    final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    await tester.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: width / boundary.size.width);
      final raw = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      _frames.add(img.Image.fromBytes(width: image.width, height: image.height, bytes: raw!.buffer, numChannels: 4));
      _delays.add(centis);
    });
  }

  /// Holds the last frame longer.
  void hold(int centis) => _delays[_delays.length - 1] += centis;

  void save(String path) {
    final enc = img.GifEncoder(repeat: 0, samplingFactor: 4, dither: img.DitherKernel.none);
    for (var i = 0; i < _frames.length; i++) {
      enc.addFrame(_frames[i], duration: _delays[i]);
    }
    File(path)
      ..createSync(recursive: true)
      ..writeAsBytesSync(enc.finish()!);
    // ignore: avoid_print
    print('$path: ${_frames.length} frames, ${(File(path).lengthSync() / 1024).round()} KB');
  }
}

void main() {
  testWidgets('README animations', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    // Real network, for the cover served from this test.
    HttpOverrides.global = null;
    LyricVideoService.debugSupported = true;
    await tester.runAsync(_loadFonts);

    final cover = (await tester.runAsync(_cover))!;
    final server = (await tester.runAsync(() => HttpServer.bind(InternetAddress.loopbackIPv4, 0)))!;
    server.listen((r) {
      r.response.headers.contentType = ContentType('image', 'png');
      r.response.add(cover);
      r.response.close();
    });

    tester.view.physicalSize = const Size(1080, 2280);
    tester.view.devicePixelRatio = 2.625;
    tester.view.padding = const FakeViewPadding(top: 63, bottom: 40);
    addTearDown(tester.view.reset);

    final track = Track(
      source: TrackSource.file,
      ref: 'demo',
      title: 'Hold On to the Night',
      artist: 'Nia Rivers',
      artwork: 'http://127.0.0.1:${server.port}/cover.png',
      duration: const Duration(minutes: 3, seconds: 24),
    );
    LyricsService.debugSeed(
      track,
      Lyrics(source: 'LRCLIB', synced: [
        for (final (s, t) in _lines) LyricLine(Duration(milliseconds: (s * 1000).round()), t),
      ]),
    );
    final player = _Player(track)..at(const Duration(milliseconds: 2400));
    final key = GlobalKey();

    await tester.pumpWidget(RepaintBoundary(
      key: key,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: buildTheme(Brightness.dark),
        home: LyricsScreen(player: player),
      ),
    ));
    // Let the cover load (real I/O) and the blur settle.
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 150)));
      await tester.pump(const Duration(milliseconds: 100));
    }

    // 1. Lyrics following the song: about 13 seconds of song, played a
    // little faster (12.5 fps).
    final sync = _Gif(280);
    var pos = const Duration(milliseconds: 2400);
    while (pos < const Duration(milliseconds: 15400)) {
      player.at(pos);
      await tester.pump(const Duration(milliseconds: 80));
      await sync.grab(tester, key);
      pos += const Duration(milliseconds: 100);
    }
    sync.save('../docs/screenshots/lyrics-sync.gif');

    // 2. Select lines and share them as a card.
    final share = _Gif(280);
    Future<void> frames(int n, {int centis = 8}) async {
      for (var i = 0; i < n; i++) {
        await tester.pump(Duration(milliseconds: centis * 10));
        await share.grab(tester, key, centis: centis);
      }
    }

    await frames(6);
    await tester.longPress(find.text("But I won't let this slip away"));
    await frames(8);
    await tester.tap(find.text('Stay with me until the day'));
    await frames(10);
    await tester.tap(find.text('Share'));
    // The card: cover look, then gradients, then square.
    await frames(10);
    share.hold(60);
    final looks = find.byWidgetPredicate((w) => w.runtimeType.toString() == '_LookDot');
    for (final i in [1, 3, 5]) {
      await tester.tap(looks.at(i));
      await frames(5);
      share.hold(45);
    }
    await tester.tap(find.text('Square'));
    await frames(5);
    share.hold(60);
    await tester.tap(looks.at(0));
    await frames(5);
    share.hold(120);
    share.save('../docs/screenshots/lyric-share.gif');

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 16)); // HTTP keep-alive timer
    await tester.runAsync(() => server.close(force: true));
    debugDefaultTargetPlatformOverride = null;
  });
}
