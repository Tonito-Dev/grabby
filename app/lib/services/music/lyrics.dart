import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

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

  Map<String, Object?> toJson() => {
        'synced': [for (final l in synced) [l.at.inMilliseconds, l.text]],
        'plain': plain,
        'instrumental': instrumental,
        'source': source,
      };

  static Lyrics? fromJson(Object? j) {
    if (j is! Map) return null;
    final lines = <LyricLine>[];
    for (final e in (j['synced'] as List? ?? const [])) {
      if (e is List && e.length == 2 && e[0] is num && e[1] is String) {
        lines.add(LyricLine(Duration(milliseconds: (e[0] as num).toInt()), e[1] as String));
      }
    }
    return Lyrics(synced: lines, plain: j['plain'] as String?, instrumental: j['instrumental'] == true, source: j['source'] as String?);
  }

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

  /// The song a track's saved lyrics belong to: a downloaded file maps to
  /// the YouTube song it came from, so both share one copy. Set by the app.
  static String? Function(Track track)? aliasFor;

  /// Whether a track is downloaded; its lyrics are then kept for good.
  /// Lyrics of songs that were only played are kept too, but the oldest go
  /// once there are many.
  static bool Function(Track track)? isDownloaded;

  static String _key(Track t) => aliasFor?.call(t) ?? t.id;

  /// Sets a track's lyrics without looking them up. For tests and the
  /// README's rendered screens.
  static void debugSeed(Track track, Lyrics? lyrics) => _cache[_key(track)] = lyrics;

  /// Lyrics for [track], or null when none are found. Saved lyrics (of
  /// downloaded songs) work offline.
  static Future<Lyrics?> forTrack(Track track) {
    final key = _key(track);
    if (_cache.containsKey(key)) return Future.value(_cache[key]);
    return _pending[key] ??= _resolve(track, key).then((l) {
      _pending.remove(key);
      return _cache[key] = l;
    });
  }

  /// Fetches and saves the lyrics of a song being downloaded, so they are
  /// there offline with the file.
  static Future<void> keep(Track track) async {
    final key = _key(track);
    final saved = await _read(key);
    if (saved != null && (saved.hasSynced || saved.instrumental)) {
      // Played before: move it to the kept lyrics so it is never cleared.
      await _write(key, saved, kept: true);
      return;
    }
    final l = await forTrack(track);
    if (l != null) await _write(key, l, kept: true);
  }

  /// Starts fetching (and saving) the lyrics of a song as it starts
  /// playing, so they are ready the moment the lyrics are opened.
  static void prefetch(Track track) => unawaited(forTrack(track));

  static Future<Lyrics?> _resolve(Track track, String key) async {
    final saved = await _read(key);
    // Timed lyrics are final; plain ones are worth replacing when a timed
    // version turns up later.
    if (saved != null && (saved.hasSynced || saved.instrumental)) return saved;
    final online = await _lookup(track);
    if (online == null) return saved;
    if (saved != null && !online.hasSynced && !online.instrumental) return saved;
    unawaited(_write(key, online, kept: isDownloaded?.call(track) ?? false));
    return online;
  }

  // ── Saved lyrics ──────────────────────────────────────────────────────

  /// Lyrics of played songs kept at most; the oldest are cleared first.
  static const _playedLimit = 400;

  static Future<Directory?> _dir(bool kept) async {
    try {
      return Directory('${(await getApplicationSupportDirectory()).path}/lyrics/${kept ? 'kept' : 'played'}');
    } catch (_) {
      return null; // No storage (tests, unsupported platform).
    }
  }

  static String _name(String key) => '${key.replaceAll(RegExp(r'[^\w\-]'), '_')}.json';

  static Future<Lyrics?> _read(String key) async {
    for (final kept in [true, false]) {
      try {
        final dir = await _dir(kept);
        final f = dir == null ? null : File('${dir.path}/${_name(key)}');
        if (f == null || !f.existsSync()) continue;
        return Lyrics.fromJson(jsonDecode(await f.readAsString()));
      } catch (_) {}
    }
    return null;
  }

  static Future<void> _write(String key, Lyrics l, {required bool kept}) async {
    try {
      final dir = await _dir(kept);
      if (dir == null) return;
      await dir.create(recursive: true);
      await File('${dir.path}/${_name(key)}').writeAsString(jsonEncode(l.toJson()), flush: true);
      if (kept) {
        // One copy is enough.
        final played = await _dir(false);
        final old = played == null ? null : File('${played.path}/${_name(key)}');
        if (old != null && old.existsSync()) await old.delete();
      } else {
        await _trim(dir);
      }
    } catch (_) {}
  }

  static Future<void> _trim(Directory dir) async {
    final files = dir.listSync().whereType<File>().toList();
    if (files.length <= _playedLimit) return;
    files.sort((a, b) => a.statSync().modified.compareTo(b.statSync().modified));
    for (final f in files.take(files.length - _playedLimit)) {
      try {
        f.deleteSync();
      } catch (_) {}
    }
  }

  // ── Looking up ────────────────────────────────────────────────────────

  static Future<Lyrics?> _lookup(Track track) async {
    var rawTitle = track.title, rawArtist = track.artist ?? '';
    // A downloaded file: "artist" is the site it came from, and the title is
    // often "Artist - Song (Official Video)".
    if (track.source == TrackSource.file) {
      final site = rawArtist.contains('.') || rawArtist == 'Downloaded';
      (rawArtist, rawTitle) = cleanSongTitle(rawTitle, site ? '' : rawArtist);
    }
    final title = _strip(rawTitle);
    final artists = _artists(rawArtist);
    // Only the main artist for searching: "Burna Boy, Davido" → first.
    final artist = artists.firstOrNull ?? '';
    final secs = track.duration?.inSeconds;

    final (lrclib, netease) = await (
      _lrclib(title, artist, artists, secs),
      _netease(title, artist, artists, secs),
    ).wait;
    // Both have timed lines: the one closest in length is the same
    // recording, so its timing fits best.
    final synced = [lrclib, netease].whereType<_Found>().where((f) => f.lyrics.hasSynced).toList()
      ..sort((a, b) => a.off.compareTo(b.off));
    if (synced.isNotEmpty) return synced.first.lyrics;
    if (lrclib?.lyrics.instrumental ?? false) return lrclib!.lyrics;
    // No timed lines anywhere: the best plain text.
    if (lrclib?.lyrics.plain?.isNotEmpty ?? false) return lrclib!.lyrics;
    if (track.isYouTube) {
      final yt = await _youtubeMusic(track.ref);
      if (yt != null) return yt;
    }
    if (artist.isNotEmpty) return _lyricsOvh(title, artist);
    return null;
  }

  // ── LRCLIB ────────────────────────────────────────────────────────────

  static Future<_Found?> _lrclib(String title, String artist, List<String> artists, int? secs) async {
    Lyrics? parse(Map r) {
      final synced = parseLrc((r['syncedLyrics'] as String?) ?? '');
      final plain = (r['plainLyrics'] as String?)?.trim();
      final instrumental = r['instrumental'] == true;
      if (synced.isEmpty && (plain ?? '').isEmpty && !instrumental) return null;
      return Lyrics(synced: synced, plain: plain, instrumental: instrumental, source: 'LRCLIB');
    }

    // Several searches at once, since songs are filed in different ways:
    // the exact entry, a free search, a search by fields, and the title
    // alone (in case the artist is spelt differently).
    final responses = await Future.wait([
      if (artist.isNotEmpty)
        _getJson(Uri.https('lrclib.net', '/api/get', {'track_name': title, 'artist_name': artist, 'duration': ?secs?.toString()})),
      _getJson(Uri.https('lrclib.net', '/api/search', {'q': '$artist $title'.trim()})),
      if (artist.isNotEmpty) _getJson(Uri.https('lrclib.net', '/api/search', {'track_name': title, 'artist_name': artist})),
      if (artist.isNotEmpty) _getJson(Uri.https('lrclib.net', '/api/search', {'track_name': title})),
    ]);
    final byId = <Object?, Map>{};
    for (final r in responses) {
      for (final e in r is List ? r.whereType<Map>() : r is Map ? [r] : const <Map>[]) {
        byId.putIfAbsent(e['id'] ?? e.hashCode, () => e);
      }
    }

    // Timed lyrics matter most (they scroll with the song), then the same
    // length (the same recording, so the timing fits), then how close the
    // title is. A close title counts: the same song is often filed as
    // "Mapenzi Run Dunia" and "Mapenzi Yana Run Dunia".
    _Scored? best;
    for (final r in byId.values) {
      final t = _similar(r['trackName'] as String?, title);
      if (t < 0.5) continue;
      final artistOk = artists.isEmpty || _artistMatch(r['artistName'] as String?, artists);
      final d = (r['duration'] as num?)?.round();
      final off = secs == null || d == null ? 30 : (d - secs).abs();
      // Another artist's song with a similar name: only if it is clearly the
      // same recording.
      if (!artistOk && !(t == 1 && off <= 2)) continue;
      var score = 3 * t + (artistOk ? 1 : 0);
      if ((r['syncedLyrics'] as String?)?.isNotEmpty ?? false) score += 5;
      if (secs != null && d != null) score += off <= 3 ? 4 : off <= 8 ? 2 : off > 20 ? -4 : 0;
      final l = parse(r);
      if (l == null) continue;
      if (best == null || score > best.score) best = _Scored(score, _Found(l, off));
    }
    return best?.found;
  }

  // ── NetEase ───────────────────────────────────────────────────────────

  static Future<_Found?> _netease(String title, String artist, List<String> artists, int? secs) async {
    final found = await _getJson(Uri.https('music.163.com', '/api/search/get', {
      's': '$artist $title'.trim(),
      'type': '1',
      'limit': '12',
    }));
    final songs = _at(found, const ['result', 'songs']);
    if (songs is! List) return null;
    // A song whose title matches closely, by the same artist when we know
    // it, and about as long: remixes and covers are skipped.
    Map? best;
    var bestScore = -1.0, bestOff = 30;
    for (final s in songs.whereType<Map>()) {
      final t = _similar(s['name'] as String?, title);
      if (t < 0.75) continue;
      final names = (s['artists'] as List?)?.whereType<Map>().map((a) => a['name'] as String? ?? '').join(', ');
      if (artists.isNotEmpty && !_artistMatch(names, artists)) continue;
      final ms = (s['duration'] as num?)?.toInt();
      final off = secs == null || ms == null ? 30 : (ms / 1000 - secs).abs().round();
      if (secs != null && ms != null && off > 6) continue;
      final score = 3 * t + (off <= 3 ? 2 : 0);
      if (score > bestScore) (best, bestScore, bestOff) = (s, score, off);
    }
    if (best == null) return null;
    final lyric = await _getJson(Uri.https('music.163.com', '/api/song/lyric', {'id': '${best['id']}', 'lv': '1'}));
    final lrc = _at(lyric, const ['lrc', 'lyric']) as String?;
    if (lrc == null || lrc.isEmpty) return null;
    final lines = parseLrc(lrc).where((l) => !_credit.hasMatch(l.text)).toList();
    if (lines.length < 4) return null;
    return _Found(Lyrics(synced: lines, source: 'NetEase Cloud Music'), bestOff);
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
    String norm(String s) => _fold(_strip(s).toLowerCase()).replaceAll(RegExp(r"[^\p{L}\p{N}]+", unicode: true), '');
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
        _fold(_strip(s).toLowerCase()).split(RegExp(r"[^\p{L}\p{N}]+", unicode: true)).where((w) => w.isNotEmpty).toSet();
    final x = words(a), y = words(b);
    if (x.isEmpty || y.isEmpty) return 0;
    final shorter = x.length <= y.length ? x : y, longer = identical(shorter, x) ? y : x;
    return shorter.where(longer.contains).length / shorter.length;
  }

  /// The artists named in "A, B & C feat. D" / "A x B" / "A and B".
  static List<String> _artists(String s) => s
      .replaceAll(RegExp(r'\s+(feat\.?|ft\.?|featuring)\s+', caseSensitive: false), ', ')
      .split(RegExp(r'\s*(?:,|&|\s[xX×]\s|\sand\s|\swith\s)\s*'))
      .map((a) => a.trim())
      .where((a) => a.isNotEmpty && a.toLowerCase() != 'various artists')
      .toList();

  /// Whether any artist in [found] is one of ours ("Ali Kiba" = "Alikiba").
  static bool _artistMatch(String? found, List<String> ours) {
    if (found == null) return false;
    final theirs = _artists(found);
    return theirs.any((t) => ours.any((o) => _same(t, o)));
  }

  /// Accents removed, so "Comment ça va" matches "Comment ca va".
  static String _fold(String s) {
    const from = 'àáâäãåāèéêëēìíîïīòóôöõøōùúûüūçñýÿ';
    const to = 'aaaaaaaeeeeeiiiiiooooooouuuuucnyy';
    final b = StringBuffer();
    for (final r in s.runes) {
      final c = String.fromCharCode(r);
      final i = from.indexOf(c);
      b.write(i < 0 ? c : to[i]);
    }
    return b.toString();
  }

  /// "feat. X", "ft X", "(Remix)" and the like confuse the lookup.
  static String _strip(String s) => s
      .replaceAll(RegExp(r'\s*[\(\[]?\s*(feat\.?|ft\.?|featuring)\s.*$', caseSensitive: false), '')
      .replaceAll(RegExp(r'\s*[\(\[][^\)\]]*[\)\]]'), '')
      .trim();
}

/// Lyrics a source found, and how far (seconds) its song's length is from
/// ours; 30 when unknown.
class _Found {
  const _Found(this.lyrics, this.off);
  final Lyrics lyrics;
  final int off;
}

class _Scored {
  const _Scored(this.score, this.found);
  final double score;
  final _Found found;
}

final _label = RegExp(r'^\[[^\]]*\]$');
final _lrcTime = RegExp(r'\[(\d+):(\d{1,2})(?:[.:](\d{1,3}))?\]');

/// Parses LRC text ("[01:02.34] line") into timed lines, sorted.
List<LyricLine> parseLrc(String lrc) {
  final out = <LyricLine>[];
  for (final raw in const LineSplitter().convert(lrc)) {
    final stamps = _lrcTime.allMatches(raw).toList();
    if (stamps.isEmpty) continue;
    final text = raw.substring(stamps.last.end).trim();
    // Section labels some sources include ("[Intro: Kizz Daniel]", "[Chorus]").
    if (_label.hasMatch(text)) continue;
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
