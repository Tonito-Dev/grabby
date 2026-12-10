import 'dart:convert';
import 'dart:io';

import 'track.dart';

/// One timed line of synced lyrics.
class LyricLine {
  const LyricLine(this.at, this.text);
  final Duration at;
  final String text;
}

/// Lyrics for a song: timed lines when available, otherwise plain text.
class Lyrics {
  const Lyrics({this.synced = const [], this.plain, this.instrumental = false, this.source});
  final List<LyricLine> synced;
  final String? plain;
  final bool instrumental;

  /// Where the lyrics came from, shown as credit.
  final String? source;

  bool get hasSynced => synced.isNotEmpty;

  /// Index of the line being sung at [position], or -1 before the first.
  int lineAt(Duration position) {
    var lo = 0, hi = synced.length - 1, found = -1;
    while (lo <= hi) {
      final mid = (lo + hi) >> 1;
      if (synced[mid].at <= position) {
        found = mid;
        lo = mid + 1;
      } else {
        hi = mid - 1;
      }
    }
    return found;
  }
}

/// Song lyrics from several free sources, best first. Only the song title,
/// artist and length (and the YouTube video id) are sent.
///
/// 1. LRCLIB (lrclib.net): open database of time-synced lyrics.
/// 2. NetEase Cloud Music: very large catalogue of synced lyrics.
/// 3. YouTube Music: plain lyrics licensed from Musixmatch (YouTube songs).
/// 4. lyrics.ovh: plain lyrics.
///
/// The synced sources are asked together; plain text is only used when no
/// source has timed lines.
class LyricsService {
  LyricsService._();

  static final _cache = <String, Lyrics?>{};
  static final _pending = <String, Future<Lyrics?>>{};

  /// Lyrics for [track], or null when none are found.
  static Future<Lyrics?> forTrack(Track track) {
    if (_cache.containsKey(track.id)) return Future.value(_cache[track.id]);
    return _pending[track.id] ??= _lookup(track).then((l) {
      _pending.remove(track.id);
      return _cache[track.id] = l;
    });
  }

  static Future<Lyrics?> _lookup(Track track) async {
    final title = _strip(track.title);
    // Only the main artist: "Burna Boy, Davido" and "Rema x Selena" → first.
    final artist = _strip(track.artist ?? '').split(RegExp(r'\s*(?:,|&|\sx|\sand)\s+')).first.trim();
    final secs = track.duration?.inSeconds;

    final (lrclib, netease) = await (
      _lrclib(title, artist, secs),
      _netease(title, artist, secs),
    ).wait;
    for (final l in [lrclib, netease]) {
      if (l != null && l.hasSynced) return l;
    }
    if (lrclib?.instrumental ?? false) return lrclib;
    // No timed lines anywhere: the best plain text.
    if (lrclib?.plain?.isNotEmpty ?? false) return lrclib;
    if (track.isYouTube) {
      final yt = await _youtubeMusic(track.ref);
      if (yt != null) return yt;
    }
    if (artist.isNotEmpty) return _lyricsOvh(title, artist);
    return null;
  }

  // ── LRCLIB ────────────────────────────────────────────────────────────

  static Future<Lyrics?> _lrclib(String title, String artist, int? secs) async {
    Lyrics? parse(Map<String, dynamic> r) {
      final synced = parseLrc((r['syncedLyrics'] as String?) ?? '');
      final plain = (r['plainLyrics'] as String?)?.trim();
      final instrumental = r['instrumental'] == true;
      if (synced.isEmpty && (plain ?? '').isEmpty && !instrumental) return null;
      return Lyrics(synced: synced, plain: plain, instrumental: instrumental, source: 'LRCLIB');
    }

    if (artist.isNotEmpty) {
      final exact = await _getJson(Uri.https('lrclib.net', '/api/get', {
        'track_name': title,
        'artist_name': artist,
        'duration': ?secs?.toString(),
      }));
      if (exact is Map<String, dynamic>) {
        final l = parse(exact);
        if (l != null && (l.hasSynced || l.instrumental)) return l;
      }
    }
    final results = await _getJson(Uri.https('lrclib.net', '/api/search', {'q': '$artist $title'.trim()}));
    if (results is! List || results.isEmpty) return null;
    final list = results.whereType<Map<String, dynamic>>().where((r) => _similar(r['trackName'] as String?, title) >= 0.5).toList();
    if (list.isEmpty) return null;
    // Timed lyrics matter most (they scroll with the song), then the same
    // length (the same recording, so the timing fits), then the title. A
    // close title counts: the same song is often filed as "Mapenzi Run
    // Dunia" and "Mapenzi Yana Run Dunia".
    double score(Map<String, dynamic> r) {
      var s = 0.0;
      if ((r['syncedLyrics'] as String?)?.isNotEmpty ?? false) s += 5;
      final d = (r['duration'] as num?)?.round();
      if (secs != null && d != null) {
        final off = (d - secs).abs();
        s += off <= 3 ? 4 : off <= 8 ? 2 : off > 20 ? -4 : 0;
      }
      s += 3 * _similar(r['trackName'] as String?, title);
      if (artist.isNotEmpty && _similar(r['artistName'] as String?, artist) >= 0.5) s += 1;
      return s;
    }

    list.sort((a, b) => score(b).compareTo(score(a)));
    return parse(list.first);
  }

  // ── NetEase ───────────────────────────────────────────────────────────

  static Future<Lyrics?> _netease(String title, String artist, int? secs) async {
    final found = await _getJson(Uri.https('music.163.com', '/api/search/get', {
      's': '$artist $title'.trim(),
      'type': '1',
      'limit': '8',
    }));
    final songs = _at(found, const ['result', 'songs']);
    if (songs is! List) return null;
    // A song whose title matches, by the same artist when we know it, and
    // about as long: remixes and covers are skipped.
    Map? best;
    for (final s in songs.whereType<Map>()) {
      final name = s['name'] as String?;
      final artists = (s['artists'] as List?)?.whereType<Map>().map((a) => a['name'] as String? ?? '').toList() ?? const [];
      final ms = (s['duration'] as num?)?.toInt();
      if (!_same(name, title)) continue;
      if (artist.isNotEmpty && !artists.any((a) => _same(a, artist))) continue;
      if (secs != null && ms != null && (ms / 1000 - secs).abs() > 6) continue;
      best = s;
      break;
    }
    if (best == null) return null;
    final lyric = await _getJson(Uri.https('music.163.com', '/api/song/lyric', {'id': '${best['id']}', 'lv': '1'}));
    final lrc = _at(lyric, const ['lrc', 'lyric']) as String?;
    if (lrc == null || lrc.isEmpty) return null;
    final lines = parseLrc(lrc).where((l) => !_credit.hasMatch(l.text)).toList();
    if (lines.length < 4) return null;
    return Lyrics(synced: lines, source: 'NetEase Cloud Music');
  }

  // Credit lines NetEase puts at the top ("作词 : …", "Composer: …").
  static final _credit = RegExp(
    r'^\s*(作词|作曲|编曲|制作人|混音|母带|监制|和声|吉他|贝斯|鼓|录音|弦乐|出品|Lyricist|Lyrics by|Composer|Composed by|Producer|Produced by|Arranger|Mixing|Mastering)\s*[:：]',
    caseSensitive: false,
  );

  // ── YouTube Music ─────────────────────────────────────────────────────

  static Future<Lyrics?> _youtubeMusic(String videoId) async {
    final next = await _ytMusic('next', {'videoId': videoId, 'isAudioOnly': true});
    String? browseId;
    void walk(Object? o) {
      if (browseId != null) return;
      if (o is Map) {
        final tab = o['tabRenderer'];
        if (tab is Map) {
          final id = ((tab['endpoint'] as Map?)?['browseEndpoint'] as Map?)?['browseId'] as String?;
          if (id != null && id.startsWith('MPLY')) browseId = id;
        }
        o.values.forEach(walk);
      } else if (o is List) {
        o.forEach(walk);
      }
    }

    walk(next);
    if (browseId == null) return null;
    final page = await _ytMusic('browse', {'browseId': browseId!});
    String? text, source;
    void find(Object? o) {
      if (text != null) return;
      if (o is Map) {
        final shelf = o['musicDescriptionShelfRenderer'];
        if (shelf is Map) {
          text = ((shelf['description'] as Map?)?['runs'] as List?)?.map((r) => (r as Map)['text']).join();
          source = ((shelf['footer'] as Map?)?['runs'] as List?)?.map((r) => (r as Map)['text']).join().replaceFirst('Source: ', '');
          return;
        }
        o.values.forEach(find);
      } else if (o is List) {
        o.forEach(find);
      }
    }

    find(page);
    if (text == null || text!.trim().isEmpty) return null;
    return Lyrics(plain: text!.trim(), source: source == null ? 'YouTube Music' : '$source via YouTube Music');
  }

  static Future<Object?> _ytMusic(String action, Map<String, Object> body) => _postJson(
        Uri.parse('https://music.youtube.com/youtubei/v1/$action?prettyPrint=false'),
        {
          'context': {
            'client': {'clientName': 'WEB_REMIX', 'clientVersion': '1.20261201.01.00', 'hl': 'en', 'gl': 'US'},
          },
          ...body,
        },
        headers: {'Origin': 'https://music.youtube.com'},
      );

  // ── lyrics.ovh ────────────────────────────────────────────────────────

  static Future<Lyrics?> _lyricsOvh(String title, String artist) async {
    final r = await _getJson(Uri.https('api.lyrics.ovh', '/v1/${Uri.encodeComponent(artist)}/${Uri.encodeComponent(title)}'));
    final text = (r is Map ? r['lyrics'] : null) as String?;
    if (text == null || text.trim().isEmpty) return null;
    // It sometimes splits lines oddly ("Hello,\nit's me"); keep it as given.
    return Lyrics(plain: text.replaceAll('\r', '').trim(), source: 'lyrics.ovh');
  }

  /// The value at [path] inside nested JSON maps, or null.
  static Object? _at(Object? node, List<String> path) {
    for (final key in path) {
      if (node is! Map) return null;
      node = node[key];
    }
    return node;
  }

  // ── Helpers ───────────────────────────────────────────────────────────

  static Future<Object?> _getJson(Uri uri) => _send('GET', uri);

  static Future<Object?> _postJson(Uri uri, Map<String, Object> body, {Map<String, String> headers = const {}}) =>
      _send('POST', uri, body: jsonEncode(body), headers: headers);

  static Future<Object?> _send(String method, Uri uri, {String? body, Map<String, String> headers = const {}}) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      final req = await client.openUrl(method, uri);
      req.headers.set(HttpHeaders.userAgentHeader, 'Mozilla/5.0 (Linux; Android 14) Grabby music player');
      headers.forEach(req.headers.set);
      if (body != null) {
        req.headers.contentType = ContentType.json;
        req.write(body);
      }
      final res = await req.close().timeout(const Duration(seconds: 12));
      if (res.statusCode != 200) {
        await res.drain<void>();
        return null;
      }
      return jsonDecode(await res.transform(utf8.decoder).join());
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  /// Loose title/artist comparison: case, accents of punctuation and
  /// bracketed extras ignored.
  static bool _same(String? a, String b) {
    if (a == null) return false;
    String norm(String s) => _strip(s).toLowerCase().replaceAll(RegExp(r"[^\p{L}\p{N}]+", unicode: true), '');
    final x = norm(a), y = norm(b);
    return x.isNotEmpty && y.isNotEmpty && (x == y || x.startsWith(y) || y.startsWith(x));
  }

  /// How alike two titles are, 0 to 1: the share of the shorter title's
  /// words found in the other ("Mapenzi Run Dunia" in "Mapenzi Yana Run
  /// Dunia" is 1).
  static double _similar(String? a, String b) {
    if (a == null) return 0;
    if (_same(a, b)) return 1;
    Set<String> words(String s) =>
        _strip(s).toLowerCase().split(RegExp(r"[^\p{L}\p{N}]+", unicode: true)).where((w) => w.isNotEmpty).toSet();
    final x = words(a), y = words(b);
    if (x.isEmpty || y.isEmpty) return 0;
    final shorter = x.length <= y.length ? x : y, longer = identical(shorter, x) ? y : x;
    return shorter.where(longer.contains).length / shorter.length;
  }

  /// "feat. X", "ft X", "(Remix)" and the like confuse the lookup.
  static String _strip(String s) => s
      .replaceAll(RegExp(r'\s*[\(\[]?\s*(feat\.?|ft\.?|featuring)\s.*$', caseSensitive: false), '')
      .replaceAll(RegExp(r'\s*[\(\[][^\)\]]*[\)\]]'), '')
      .trim();
}

final _lrcTime = RegExp(r'\[(\d+):(\d{1,2})(?:[.:](\d{1,3}))?\]');

/// Parses LRC text ("[01:02.34] line") into timed lines, sorted.
List<LyricLine> parseLrc(String lrc) {
  final out = <LyricLine>[];
  for (final raw in const LineSplitter().convert(lrc)) {
    final stamps = _lrcTime.allMatches(raw).toList();
    if (stamps.isEmpty) continue;
    final text = raw.substring(stamps.last.end).trim();
    for (final m in stamps) {
      final frac = m.group(3) ?? '0';
      final ms = int.parse(frac.padRight(3, '0').substring(0, 3));
      out.add(LyricLine(
        Duration(minutes: int.parse(m.group(1)!), seconds: int.parse(m.group(2)!), milliseconds: ms),
        text,
      ));
    }
  }
  out.sort((a, b) => a.at.compareTo(b.at));
  return out;
}
