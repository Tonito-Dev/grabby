import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:grabby/services/youtube_clients.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

/// Live check: YouTube search, and audio that downloads all the way through
/// (YouTube cuts some clients off after the first ~500 KB, so a small range
/// request is not enough to prove a stream works).
void main() {
  test('search and stream full audio', () async {
    final yt = YoutubeExplode();
    final songs = (await yt.search.search('Adele Hello')).where((v) => v.duration != null).take(3).toList();
    expect(songs, isNotEmpty);

    final audio = await youtubeAudioStreams(yt, songs.first.id)
      ..sort((a, b) => b.bitrate.compareTo(a.bitrate));
    expect(audio, isNotEmpty);
    final best = audio.first;
    final total = best.size.totalBytes;

    final c = HttpClient();
    final req = await c.getUrl(best.url)..headers.set('Range', 'bytes=0-');
    final res = await req.close();
    final got = await res.fold<int>(0, (a, b) => a + b.length);
    c.close(force: true);
    // ignore: avoid_print
    print('${songs.first.title}: ${best.container.name} ${best.bitrate} → HTTP ${res.statusCode}, $got/$total bytes');

    expect(res.statusCode, anyOf(200, 206));
    expect(got, total);
    yt.close();
  }, timeout: const Timeout(Duration(minutes: 2)));
}
