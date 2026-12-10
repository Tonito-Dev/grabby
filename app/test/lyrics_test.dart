import 'package:flutter_test/flutter_test.dart';
import 'package:grabby/services/music/lyrics.dart';
import 'package:grabby/ui/widgets/song_download.dart';

void main() {
  test('parses LRC and drops section labels', () {
    final l = parseLrc('[00:01.50] Hello\n[00:03.00] [Chorus]\n[00:04.25][00:10.00] Again\n');
    expect(l.map((e) => e.text), ['Hello', 'Again', 'Again']);
    expect(l.first.at, const Duration(seconds: 1, milliseconds: 500));
  });

  test('saved lyrics survive a round trip', () {
    final l = Lyrics(synced: parseLrc('[00:01.00] One\n[00:02.00] Two'), plain: 'One\nTwo', source: 'LRCLIB');
    final back = Lyrics.fromJson(l.toJson())!;
    expect(back.synced.map((e) => e.text), ['One', 'Two']);
    expect(back.synced.last.at, const Duration(seconds: 2));
    expect(back.plain, 'One\nTwo');
    expect(back.source, 'LRCLIB');
    expect(Lyrics.fromJson('nonsense'), isNull);
  });

  test('finds the video id in YouTube links', () {
    expect(youtubeIdOf('https://www.youtube.com/watch?v=abc123&t=4'), 'abc123');
    expect(youtubeIdOf('https://youtu.be/xyz789'), 'xyz789');
    expect(youtubeIdOf('https://music.youtube.com/watch?v=m1'), 'm1');
    expect(youtubeIdOf('https://m.youtube.com/shorts/s1'), 's1');
    expect(youtubeIdOf('https://example.com/watch?v=no'), isNull);
  });
}
