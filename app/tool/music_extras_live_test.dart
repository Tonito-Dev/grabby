// ignore_for_file: avoid_print
import 'package:flutter_test/flutter_test.dart';
import 'package:grabby/services/music/lyrics.dart';
import 'package:grabby/services/music/youtube_music.dart';

/// Live check: synced lyrics from LRCLIB and YouTube playlists.
void main() {
  test('lyrics', () async {
    final yt = YouTubeMusic();
    for (final q in ['Burna Boy Common Person', 'Adele Hello', 'Tems Free Mind', 'Abuti itu Amajibosi', 'Diamond Platnumz Komasava']) {
      final t = (await yt.search(q)).first;
      final l = await LyricsService.forTrack(t);
      print('${t.artist} - ${t.title}: source=${l?.source} synced=${l?.synced.length} plain=${l?.plain?.length} first="${l?.synced.where((e) => e.text.isNotEmpty).firstOrNull?.text ?? l?.plain?.split('\n').first}"');
    }
    yt.close();
  }, timeout: const Timeout(Duration(minutes: 1)));

  test('song search, paging and radio', () async {
    final yt = YouTubeMusic();
    final songs = await yt.search('top hits 2026');
    expect(songs, isNotEmpty);
    expect(await yt.more(), isNotEmpty);
    final radio = await YouTubeMusic.radio(songs.first.ref);
    print('search ${songs.length}, radio after "${songs.first.title}": ${radio.length}');
    expect(radio, isNotEmpty);
    yt.close();
  }, timeout: const Timeout(Duration(minutes: 1)));

  test('playlists', () async {
    final yt = YouTubeMusic();
    final found = await yt.searchPlaylists('afrobeats 2026');
    print('found ${found.length}: ${found.take(3).map((p) => '${p.title} (${p.count})').join(' | ')}');
    expect(found, isNotEmpty);
    final c = await yt.playlist(found.first.id);
    print('loaded "${c.summary.title}" by ${c.summary.author}: ${c.tracks.length} tracks, first ${c.tracks.first.artist} - ${c.tracks.first.title}');
    expect(c.tracks, isNotEmpty);
    expect(YouTubeMusic.playlistIdIn('https://www.youtube.com/playlist?list=${found.first.id}'), found.first.id);
    yt.close();
  }, timeout: const Timeout(Duration(minutes: 2)));
}
