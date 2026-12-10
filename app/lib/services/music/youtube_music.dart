import 'dart:convert';
import 'dart:io';

import 'package:youtube_explode_dart/youtube_explode_dart.dart';

import 'track.dart';

/// A YouTube playlist as shown in results, before its songs are loaded.
class PlaylistSummary {
  const PlaylistSummary({required this.id, required this.title, this.author, this.count, this.thumb});
  final String id;
  final String title;
  final String? author;
  final int? count;
  final String? thumb;

  String get url => 'https://www.youtube.com/playlist?list=$id';
}

/// A loaded playlist and its songs.
class PlaylistContent {
  const PlaylistContent({required this.summary, required this.tracks});
  final PlaylistSummary summary;
  final List<Track> tracks;
}

/// Song search on YouTube, with paging and search-as-you-type suggestions.
class YouTubeMusic {
  final _yt = YoutubeExplode();
  VideoSearchList? _page;

  String? _musicContinuation;
  bool _usingMusic = false;

  /// YouTube Music's "Songs" filter.
  static const _songsFilter = 'EgWKAQIIAWoKEAkQBRAKEAMQBA==';

  /// First page of songs for [query]: YouTube Music's song search (clean
  /// titles, artists and album art), or plain YouTube search if that fails.
  Future<List<Track>> search(String query) async {
    try {
      final data = await _musicApi('search', {'query': query, 'params': _songsFilter});
      final songs = _musicSongs(data);
      if (songs.isNotEmpty) {
        _usingMusic = true;
        _musicContinuation = _nextToken(data);
        return songs;
      }
    } catch (_) {
      // fall back below
    }
    _usingMusic = false;
    return _videoSearch(query);
  }

  Future<List<Track>> _videoSearch(String query) async {
    _page = await _yt.search.search(query).timeout(const Duration(seconds: 20));
    // YouTube now and then answers with an empty page; one retry fixes it.
    if (_page!.isEmpty) {
      await Future<void>.delayed(const Duration(milliseconds: 400));
      _page = await _yt.search.search(query).timeout(const Duration(seconds: 20));
    }
    return _songs(_page!);
  }

  /// The next page of the last search; empty when there is no more.
  Future<List<Track>> more() async {
    if (_usingMusic) {
      final token = _musicContinuation;
      if (token == null) return const [];
      final data = await _musicApi('search', const {}, query: {'ctoken': token, 'continuation': token, 'type': 'next'});
      _musicContinuation = _nextToken(data);
      return _musicSongs(data);
    }
    final next = await _page?.nextPage();
    if (next == null) return const [];
    _page = next;
    return _songs(next);
  }

  Future<List<String>> suggestions(String query) async {
    if (query.trim().isEmpty) return const [];
    try {
      return (await _yt.search.getQuerySuggestions(query).timeout(const Duration(seconds: 6))).take(6).toList();
    } catch (_) {
      return const [];
    }
  }

  /// Songs only: no live streams, nothing empty, nothing longer than 20 min.
  List<Track> _songs(Iterable<Video> videos) => [
        for (final v in videos)
          if (!v.isLive && v.duration != null && v.duration! > Duration.zero && v.duration! <= const Duration(minutes: 20))
            Track.fromVideo(v),
      ];

  /// Playlists matching [query] (first page).
  Future<List<PlaylistSummary>> searchPlaylists(String query) async {
    try {
      final list = await _yt.search
          .searchContent(query, filter: TypeFilters.playlist)
          .timeout(const Duration(seconds: 20));
      return [
        for (final r in list.whereType<SearchPlaylist>())
          if (r.videoCount > 0)
            PlaylistSummary(
              id: r.id.value,
              title: r.title,
              count: r.videoCount,
              thumb: r.thumbnails.isEmpty ? null : r.thumbnails.last.url.toString(),
            ),
      ];
    } catch (_) {
      return const [];
    }
  }

  /// The playlist id in [text] if it is a YouTube playlist link, else null.
  static String? playlistIdIn(String text) {
    final t = text.trim();
    if (!t.contains('list=')) return null;
    return PlaylistId.parsePlaylistId(t);
  }

  /// Loads a playlist and up to [limit] of its songs.
  ///
  /// Read straight from YouTube's browse data: youtube_explode_dart 3.1.0
  /// no longer understands the playlist page layout (songs now come as
  /// `lockupViewModel` entries).
  Future<PlaylistContent> playlist(String idOrUrl, {int limit = 500}) async {
    final id = PlaylistId(idOrUrl).value;
    var page = await _browse({'browseId': 'VL$id'});
    final title = _find(page, (k, v) => k == 'pageHeaderRenderer' && v is Map)?['pageTitle'] as String?;
    final header = _find(page, (k, v) => k == 'pageHeaderViewModel' && v is Map);
    final author = header == null ? null : _firstText(_findValue(header, 'metadataParts'));

    final tracks = <Track>[];
    final seen = <String>{};
    for (var pages = 0; pages < 20 && tracks.length < limit; pages++) {
      for (final lockup in _all(page, 'lockupViewModel')) {
        final t = _trackFromLockup(lockup);
        if (t != null && seen.add(t.ref)) tracks.add(t);
      }
      final token = _find(page, (k, v) => k == 'continuationCommand' && v is Map && v['token'] is String)?['token'] as String?;
      if (token == null) break;
      page = await _browse({'continuation': token});
    }
    if (title == null && tracks.isEmpty) throw Exception('Playlist not found');
    return PlaylistContent(
      summary: PlaylistSummary(
        id: id,
        title: title ?? 'Playlist',
        author: author?.replaceFirst(RegExp(r'^by\s+', caseSensitive: false), ''),
        count: tracks.length,
        thumb: tracks.isEmpty ? null : tracks.first.thumb,
      ),
      tracks: tracks.take(limit).toList(),
    );
  }

  /// Calls YouTube Music's web API (the same one music.youtube.com uses).
  static Future<Object?> _musicApi(String action, Map<String, Object> body, {Map<String, String> query = const {}}) async {
    final client = HttpClient();
    try {
      final uri = Uri.https('music.youtube.com', '/youtubei/v1/$action', {'prettyPrint': 'false', ...query});
      final req = await client.postUrl(uri);
      req.headers
        ..contentType = ContentType.json
        ..set('Origin', 'https://music.youtube.com');
      req.write(jsonEncode({
        'context': {
          'client': {'clientName': 'WEB_REMIX', 'clientVersion': '1.20261201.01.00', 'hl': 'en', 'gl': _region},
        },
        ...body,
      }));
      final res = await req.close().timeout(const Duration(seconds: 15));
      final text = await res.transform(utf8.decoder).join();
      if (res.statusCode != 200) throw HttpException('YouTube Music answered ${res.statusCode}');
      return jsonDecode(text);
    } finally {
      client.close(force: true);
    }
  }

  /// The phone's country ("en_TZ" → "TZ"), so results match local charts.
  static final String _region = () {
    final m = RegExp(r'[_-]([A-Z]{2})').firstMatch(Platform.localeName);
    return m?.group(1) ?? 'US';
  }();

  static String? _nextToken(Object? data) =>
      _findValue(_findValue(data, 'nextContinuationData'), 'continuation') as String?;

  /// Songs in a YouTube Music search answer.
  static List<Track> _musicSongs(Object? data) {
    final out = <Track>[];
    for (final item in _all(data, 'musicResponsiveListItemRenderer')) {
      final id = _findValue(item['playlistItemData'], 'videoId') as String? ??
          _findValue(_findValue(item, 'watchEndpoint'), 'videoId') as String?;
      final cols = item['flexColumns'];
      if (id == null || cols is! List || cols.length < 2) continue;
      String col(int i) =>
          ((_findValue(cols[i], 'runs') as List?) ?? const []).map((r) => (r as Map)['text']).join();
      final title = col(0).trim();
      final parts = col(1).split(' • ').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
      if (title.isEmpty || parts.isEmpty) continue;
      final duration = _parseClock(parts.last);
      if (duration == null || duration == Duration.zero || duration > const Duration(minutes: 30)) continue;
      final thumbs = _findValue(_findValue(item, 'musicThumbnailRenderer'), 'thumbnails');
      final art = thumbs is List && thumbs.isNotEmpty ? (thumbs.last as Map)['url'] as String? : null;
      out.add(Track(
        source: TrackSource.youtube,
        ref: id,
        title: title,
        artist: parts.first,
        artwork: art,
        duration: duration,
      ));
    }
    return out;
  }

  /// YouTube Music's radio for [videoId]: the "up next" songs its
  /// recommendation algorithm picks to follow it (the seed song excluded).
  static Future<List<Track>> radio(String videoId) async {
    final client = HttpClient();
    try {
      final req = await client.postUrl(Uri.parse('https://music.youtube.com/youtubei/v1/next?prettyPrint=false'));
      req.headers
        ..contentType = ContentType.json
        ..set('Origin', 'https://music.youtube.com');
      req.write(jsonEncode({
        'context': {
          'client': {'clientName': 'WEB_REMIX', 'clientVersion': '1.20261201.01.00', 'hl': 'en', 'gl': 'US'},
        },
        'videoId': videoId,
        'playlistId': 'RDAMVM$videoId',
        'isAudioOnly': true,
      }));
      final res = await req.close().timeout(const Duration(seconds: 15));
      if (res.statusCode != 200) return const [];
      final data = jsonDecode(await res.transform(utf8.decoder).join());
      final out = <Track>[];
      final seen = <String>{videoId};
      for (final v in _all(data, 'playlistPanelVideoRenderer')) {
        final id = v['videoId'] as String?;
        if (id == null || !seen.add(id)) continue;
        String runs(Object? o) => ((o is Map ? o['runs'] : null) as List?)?.map((r) => (r as Map)['text']).join() ?? '';
        final rawTitle = runs(v['title']);
        final byline = runs(v['longBylineText']).isNotEmpty ? runs(v['longBylineText']) : runs(v['shortBylineText']);
        final channel = byline.split(' • ').first.trim();
        final duration = _parseClock(runs(v['lengthText']));
        if (rawTitle.isEmpty || duration == null || duration == Duration.zero) continue;
        final (artist, title) = cleanSongTitle(rawTitle, channel);
        out.add(Track(source: TrackSource.youtube, ref: id, title: title, artist: artist.isEmpty ? null : artist, duration: duration));
      }
      return out;
    } catch (_) {
      return const [];
    } finally {
      client.close(force: true);
    }
  }

  static Future<Map<String, dynamic>> _browse(Map<String, dynamic> body) async {
    final client = HttpClient();
    try {
      final req = await client.postUrl(Uri.parse('https://www.youtube.com/youtubei/v1/browse?prettyPrint=false'));
      req.headers.contentType = ContentType.json;
      req.write(jsonEncode({
        'context': {
          'client': {'clientName': 'WEB', 'clientVersion': '2.20260601.00.00', 'hl': 'en', 'gl': 'US'},
        },
        ...body,
      }));
      final res = await req.close().timeout(const Duration(seconds: 20));
      final text = await res.transform(utf8.decoder).join();
      if (res.statusCode != 200) throw Exception('YouTube answered ${res.statusCode}');
      return jsonDecode(text) as Map<String, dynamic>;
    } finally {
      client.close(force: true);
    }
  }

  static Track? _trackFromLockup(Map lockup) {
    if (lockup['contentType'] != 'LOCKUP_CONTENT_TYPE_VIDEO') return null;
    final id = lockup['contentId'] as String?;
    final meta = _find(lockup, (k, v) => k == 'lockupMetadataViewModel' && v is Map);
    final rawTitle = (meta?['title'] as Map?)?['content'] as String?;
    if (id == null || rawTitle == null) return null;
    final channel = _firstText(_findValue(meta!, 'metadataParts')) ?? '';
    final badge = _find(lockup, (k, v) => k == 'thumbnailBadgeViewModel' && v is Map)?['text'] as String?;
    final duration = _parseClock(badge);
    if (duration == null || duration == Duration.zero) return null; // live or upcoming
    final (artist, title) = cleanSongTitle(rawTitle, channel);
    return Track(
      source: TrackSource.youtube,
      ref: id,
      title: title,
      artist: artist.isEmpty ? null : artist,
      duration: duration,
    );
  }

  static Duration? _parseClock(String? s) {
    if (s == null || !RegExp(r'^\d+(:\d{2}){1,2}$').hasMatch(s.trim())) return null;
    final parts = s.trim().split(':').map(int.parse).toList();
    var secs = 0;
    for (final p in parts) {
      secs = secs * 60 + p;
    }
    return Duration(seconds: secs);
  }

  static String? _firstText(Object? parts) {
    if (parts is! List) return null;
    for (final p in parts) {
      if (p is! Map) continue;
      final text = p['text'] ?? _findValue(p, 'text');
      final t = text is Map ? text['content'] as String? : null;
      if (t != null && t.trim().isNotEmpty) return t.trim();
    }
    return null;
  }

  /// First value anywhere under [node] whose key/value pass [test].
  static Map? _find(Object? node, bool Function(String key, Object? value) test) {
    if (node is Map) {
      for (final e in node.entries) {
        final k = e.key as String;
        if (test(k, e.value)) return e.value is Map ? e.value as Map : null;
      }
      for (final v in node.values) {
        final r = _find(v, test);
        if (r != null) return r;
      }
    } else if (node is List) {
      for (final v in node) {
        final r = _find(v, test);
        if (r != null) return r;
      }
    }
    return null;
  }

  /// First value stored under [key] anywhere in [node].
  static Object? _findValue(Object? node, String key) {
    if (node is Map) {
      if (node.containsKey(key)) return node[key];
      for (final v in node.values) {
        final r = _findValue(v, key);
        if (r != null) return r;
      }
    } else if (node is List) {
      for (final v in node) {
        final r = _findValue(v, key);
        if (r != null) return r;
      }
    }
    return null;
  }

  /// Every map stored under [key] anywhere in [node], in document order.
  static Iterable<Map> _all(Object? node, String key) sync* {
    if (node is Map) {
      for (final e in node.entries) {
        if (e.key == key && e.value is Map) {
          yield e.value as Map;
        } else {
          yield* _all(e.value, key);
        }
      }
    } else if (node is List) {
      for (final v in node) {
        yield* _all(v, key);
      }
    }
  }

  void close() => _yt.close();
}
