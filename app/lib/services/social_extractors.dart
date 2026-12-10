import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../core/format.dart';
import '../models/media_info.dart';

/// Built-in extractors for social sites, used on phones (and on desktop when
/// yt-dlp is missing). Each one reads only what a browser would see for a
/// public post: the page itself, or a public API built for sharing.
///
/// * TikTok: the public video page (videos, photo posts, original sound),
///   with the TikWM public API as a fallback.
/// * X / Twitter: the FxTwitter public API (videos, GIFs, photos).
/// * Reddit: the public `.json` view of a post (video, audio, galleries).
/// * Anything else: the page's Open Graph tags (og:video / og:image), which
///   most sites publish for link previews.
class SocialExtractors {
  SocialExtractors._();

  static const _ua =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/131.0 Safari/537.36';

  static String _host(String url) => Uri.tryParse(url)?.host.toLowerCase().replaceFirst('www.', '') ?? '';

  static bool _is(String url, List<String> hosts) {
    final h = _host(url);
    return hosts.any((x) => h == x || h.endsWith('.$x'));
  }

  static bool isTikTok(String url) => _is(url, ['tiktok.com']);
  static bool isX(String url) => _is(url, ['x.com', 'twitter.com']);
  static bool isReddit(String url) => _is(url, ['reddit.com', 'redd.it']);
  static bool isInstagram(String url) => _is(url, ['instagram.com']);

  /// Resolves [url] with the matching site extractor, or null if no site
  /// extractor applies.
  static Future<MediaInfo?> forSite(String url) async {
    if (isTikTok(url)) return _tiktok(url);
    if (isX(url)) return _x(url);
    if (isReddit(url)) return _reddit(url);
    return null;
  }

  /// Reads Open Graph media from an HTML page, or null when there is none.
  static Future<MediaInfo?> openGraph(String url) async {
    final page = await _get(url, maxBytes: 3 << 20);
    final html = page.body;
    String? meta(String key) {
      final a = RegExp('<meta[^>]+(?:property|name)=["\']$key["\'][^>]*content=["\']([^"\']+)["\']', caseSensitive: false)
          .firstMatch(html);
      final b = RegExp('<meta[^>]+content=["\']([^"\']+)["\'][^>]*(?:property|name)=["\']$key["\']', caseSensitive: false)
          .firstMatch(html);
      final v = (a ?? b)?.group(1);
      return v == null ? null : _unescapeHtml(v);
    }

    final video = meta('og:video:secure_url') ?? meta('og:video:url') ?? meta('og:video') ?? meta('twitter:player:stream');
    final image = meta('og:image:secure_url') ?? meta('og:image') ?? meta('twitter:image');
    final title = meta('og:title') ?? meta('twitter:title') ?? _host(url);
    final site = meta('og:site_name') ?? _host(url);
    final videoOk = video != null && !video.contains('/embed') && RegExp(r'\.(mp4|webm|mov|m4v)(\?|$)', caseSensitive: false).hasMatch(video);
    if (!videoOk && image == null) return null;

    final base = sanitizeFilename(title, maxLength: 90);
    String abs(String u) => Uri.parse(page.finalUrl).resolve(u).toString();
    return MediaInfo(
      sourceUrl: url,
      title: title,
      author: site,
      thumbnail: image == null ? null : abs(image),
      isVideoSite: true,
      formats: [
        if (videoOk) _fmt('og-video', FormatType.video, 'Video', 'MP4', 'mp4', '$base.mp4', abs(video), recommended: true),
        if (image != null)
          _fmt('og-image', FormatType.image, 'Image', _extOf(image).toUpperCase(), _extOf(image), '$base.${_extOf(image)}', abs(image),
              recommended: !videoOk),
      ],
    );
  }

  // ── TikTok ────────────────────────────────────────────────────────────

  static Future<MediaInfo> _tiktok(String url) async {
    try {
      return await _tiktokPage(url);
    } catch (_) {
      return _tikwm(url);
    }
  }

  static Future<MediaInfo> _tiktokPage(String url) async {
    final page = await _get(url, maxBytes: 4 << 20);
    final m = RegExp(r'<script id="__UNIVERSAL_DATA_FOR_REHYDRATION__"[^>]*>(.*?)</script>', dotAll: true)
        .firstMatch(page.body);
    if (m == null) throw const FormatException('TikTok page data not found');
    final data = jsonDecode(m.group(1)!) as Map<String, dynamic>;
    final item = (((data['__DEFAULT_SCOPE__'] as Map?)?['webapp.video-detail'] as Map?)?['itemInfo'] as Map?)?['itemStruct']
        as Map<String, dynamic>?;
    if (item == null) throw const FormatException('TikTok post not available');

    final author = (item['author'] as Map?)?['uniqueId'] as String? ?? 'tiktok';
    final desc = (item['desc'] as String?)?.trim() ?? '';
    final title = desc.isEmpty ? 'TikTok by @$author' : desc;
    final base = sanitizeFilename('$author - ${desc.isEmpty ? item['id'] : desc}', maxLength: 90);
    // The video URLs only play with the cookies TikTok just set.
    final headers = {'Referer': 'https://www.tiktok.com/', if (page.cookies.isNotEmpty) 'Cookie': page.cookies};

    final video = item['video'] as Map? ?? {};
    final music = item['music'] as Map? ?? {};
    final images = ((item['imagePost'] as Map?)?['images'] as List?) ?? const [];
    final formats = <MediaFormat>[];

    if (images.isNotEmpty) {
      for (var i = 0; i < images.length; i++) {
        final list = ((images[i] as Map)['imageURL'] as Map?)?['urlList'] as List?;
        if (list == null || list.isEmpty) continue;
        formats.add(_fmt('img$i', FormatType.image, 'Photo ${i + 1}', 'JPG', 'jpg', '$base ${i + 1}.jpg', list.first as String,
            recommended: i == 0, headers: headers));
      }
    } else {
      final play = video['playAddr'] as String?;
      final vw = (video['width'] as num?)?.toInt(), vh = (video['height'] as num?)?.toInt();
      final height = vw != null && vh != null ? (vw < vh ? vw : vh) : vh;
      if (play != null && play.isNotEmpty) {
        formats.add(_fmt('video', FormatType.video, height != null ? '${height}p' : 'Video', 'No watermark · MP4', 'mp4', '$base.mp4', play,
            recommended: true, headers: headers));
      }
      final wm = video['downloadAddr'] as String?;
      if (wm != null && wm.isNotEmpty && wm != play) {
        formats.add(_fmt('video-wm', FormatType.video, 'With watermark', 'MP4', 'mp4', '$base (watermark).mp4', wm, headers: headers));
      }
    }
    final sound = music['playUrl'] as String?;
    if (sound != null && sound.isNotEmpty) {
      final name = (music['title'] as String?) ?? 'Original sound';
      formats.add(_fmt('music', FormatType.audio, name, 'MP3 · by ${music['authorName'] ?? author}', 'mp3',
          '${sanitizeFilename(name, maxLength: 80)}.mp3', sound, headers: headers));
    }
    if (formats.isEmpty) throw const FormatException('Nothing to download in this TikTok');

    return MediaInfo(
      sourceUrl: url,
      title: title,
      author: '@$author · TikTok',
      thumbnail: (video['cover'] as String?) ?? (video['originCover'] as String?),
      duration: (video['duration'] as num?) != null ? Duration(seconds: (video['duration'] as num).toInt()) : null,
      isVideoSite: true,
      formats: formats,
    );
  }

  /// TikWM: a public TikTok API, used when TikTok's own page does not answer.
  static Future<MediaInfo> _tikwm(String url) async {
    final res = await _get('https://www.tikwm.com/api/?hd=1&url=${Uri.encodeComponent(url)}');
    final json = jsonDecode(res.body) as Map<String, dynamic>;
    final d = json['data'] as Map<String, dynamic>?;
    if (json['code'] != 0 || d == null) {
      throw Exception('This TikTok is private, deleted or not available in your region.');
    }
    String abs(String u) => u.startsWith('http') ? u : 'https://www.tikwm.com$u';
    final author = ((d['author'] as Map?)?['unique_id'] as String?) ?? 'tiktok';
    final desc = (d['title'] as String?)?.trim() ?? '';
    final base = sanitizeFilename('$author - ${desc.isEmpty ? d['id'] : desc}', maxLength: 90);
    final images = (d['images'] as List?) ?? const [];
    final formats = <MediaFormat>[
      if (images.isNotEmpty)
        for (var i = 0; i < images.length; i++)
          _fmt('img$i', FormatType.image, 'Photo ${i + 1}', 'JPG', 'jpg', '$base ${i + 1}.jpg', abs(images[i] as String), recommended: i == 0)
      else ...[
        if (d['hdplay'] != null && '${d['hdplay']}'.isNotEmpty)
          _fmt('hd', FormatType.video, 'HD', 'No watermark · MP4', 'mp4', '$base.mp4', abs(d['hdplay'] as String),
              size: (d['hd_size'] as num?)?.toInt(), recommended: true),
        if (d['play'] != null)
          _fmt('sd', FormatType.video, 'SD', 'No watermark · MP4', 'mp4', '$base (SD).mp4', abs(d['play'] as String),
              size: (d['size'] as num?)?.toInt(), recommended: d['hdplay'] == null || '${d['hdplay']}'.isEmpty),
      ],
      if (d['music'] != null)
        _fmt('music', FormatType.audio, ((d['music_info'] as Map?)?['title'] as String?) ?? 'Original sound', 'MP3', 'mp3',
            '$base.mp3', abs(d['music'] as String)),
    ];
    return MediaInfo(
      sourceUrl: url,
      title: desc.isEmpty ? 'TikTok by @$author' : desc,
      author: '@$author · TikTok',
      thumbnail: d['cover'] == null ? null : abs(d['cover'] as String),
      duration: (d['duration'] as num?) != null ? Duration(seconds: (d['duration'] as num).toInt()) : null,
      isVideoSite: true,
      formats: formats,
    );
  }

  // ── X / Twitter ───────────────────────────────────────────────────────

  static Future<MediaInfo> _x(String url) async {
    final m = RegExp(r'/([^/?#]+)/status(?:es)?/(\d+)').firstMatch(Uri.parse(url).path);
    if (m == null) throw const FormatException('Open a post (…/status/…) to download its media.');
    final res = await _get('https://api.fxtwitter.com/${m.group(1)}/status/${m.group(2)}');
    final tweet = (jsonDecode(res.body) as Map<String, dynamic>)['tweet'] as Map<String, dynamic>?;
    if (tweet == null) throw Exception('This post is private or was deleted.');
    final author = (tweet['author'] as Map?)?['screen_name'] as String? ?? 'x';
    final text = (tweet['text'] as String?)?.trim() ?? '';
    final media = (((tweet['media'] as Map?)?['all']) as List?) ?? const [];
    if (media.isEmpty) throw Exception('This post has no photos or videos.');
    final base = sanitizeFilename('$author - ${text.isEmpty ? m.group(2) : text}', maxLength: 90);
    var n = 0;
    final formats = <MediaFormat>[];
    for (final raw in media) {
      final e = raw as Map;
      final type = e['type'] as String?;
      final u = e['url'] as String?;
      if (u == null) continue;
      n++;
      final suffix = media.length > 1 ? ' $n' : '';
      if (type == 'photo') {
        final big = u.contains('?') ? u : '$u?name=orig';
        formats.add(_fmt('p$n', FormatType.image, 'Photo$suffix', 'JPG', 'jpg', '$base$suffix.jpg', big, recommended: formats.isEmpty));
      } else {
        final h = (e['height'] as num?)?.toInt();
        formats.add(_fmt('v$n', FormatType.video, type == 'gif' ? 'GIF$suffix' : (h != null ? '${h}p$suffix' : 'Video$suffix'), 'MP4', 'mp4',
            '$base$suffix.mp4', u, recommended: formats.isEmpty));
      }
    }
    final first = media.first as Map;
    return MediaInfo(
      sourceUrl: url,
      title: text.isEmpty ? 'Post by @$author' : text,
      author: '@$author · X',
      thumbnail: (first['thumbnail_url'] ?? (first['type'] == 'photo' ? first['url'] : null)) as String?,
      isVideoSite: true,
      formats: formats,
    );
  }

  // ── Reddit ────────────────────────────────────────────────────────────

  static Future<MediaInfo> _reddit(String url) async {
    try {
      return await _redditJson(url);
    } on FormatException {
      throw Exception('Reddit is not letting apps without a Reddit account read this post right now. '
          'Links from Reddit work in grabby on a computer with yt-dlp installed.');
    } on HttpException {
      throw Exception('Reddit is not letting apps without a Reddit account read this post right now. '
          'Links from Reddit work in grabby on a computer with yt-dlp installed.');
    }
  }

  static Future<MediaInfo> _redditJson(String url) async {
    // Short /s/ links redirect to the full post first.
    final page = await _get(url, maxBytes: 64 << 10);
    final post = Uri.parse(page.finalUrl).replace(query: '', fragment: '').toString().replaceAll(RegExp(r'[/?]+$'), '');
    final res = await _get('$post.json?raw_json=1');
    final listing = jsonDecode(res.body);
    final d = (((listing is List ? listing.first : listing) as Map)['data']['children'] as List).first['data'] as Map<String, dynamic>;
    final title = (d['title'] as String?) ?? 'Reddit post';
    final base = sanitizeFilename(title, maxLength: 90);
    final formats = <MediaFormat>[];

    final rv = ((d['secure_media'] ?? d['media']) as Map?)?['reddit_video'] as Map?;
    if (rv != null) {
      final v = (rv['fallback_url'] as String).split('?').first;
      final h = (rv['height'] as num?)?.toInt();
      formats.add(_fmt('video', FormatType.video, h != null ? '${h}p' : 'Video', 'MP4 · no sound', 'mp4', '$base.mp4', v, recommended: true));
      final audio = v.replaceFirst(RegExp(r'DASH_\d+'), 'DASH_AUDIO_128');
      formats.add(_fmt('audio', FormatType.audio, 'Sound', 'M4A', 'm4a', '$base.m4a', audio));
    } else if (d['is_gallery'] == true && d['media_metadata'] is Map) {
      final meta = d['media_metadata'] as Map;
      final order = ((d['gallery_data'] as Map?)?['items'] as List?)?.map((e) => e['media_id']).toList() ?? meta.keys.toList();
      var i = 0;
      for (final id in order) {
        final s = (meta[id] as Map?)?['s'] as Map?;
        final u = (s?['u'] ?? s?['gif']) as String?;
        if (u == null) continue;
        i++;
        final ext = _extOf(u);
        formats.add(_fmt('g$i', FormatType.image, 'Photo $i', ext.toUpperCase(), ext, '$base $i.$ext', u, recommended: i == 1));
      }
    } else {
      final u = d['url_overridden_by_dest'] as String? ?? d['url'] as String?;
      if (u != null && RegExp(r'\.(jpe?g|png|gif|webp)(\?|$)', caseSensitive: false).hasMatch(u)) {
        final ext = _extOf(u);
        formats.add(_fmt('img', FormatType.image, 'Image', ext.toUpperCase(), ext, '$base.$ext', u, recommended: true));
      }
    }
    if (formats.isEmpty) throw Exception('This Reddit post has no video or images.');
    final thumb = (((d['preview'] as Map?)?['images'] as List?)?.firstOrNull as Map?)?['source']?['url'] as String?;
    return MediaInfo(
      sourceUrl: url,
      title: title,
      author: 'r/${d['subreddit'] ?? 'reddit'} · Reddit',
      thumbnail: thumb,
      duration: (rv?['duration'] as num?) != null ? Duration(seconds: (rv!['duration'] as num).toInt()) : null,
      isVideoSite: true,
      formats: formats,
    );
  }

  // ── Helpers ───────────────────────────────────────────────────────────

  static MediaFormat _fmt(
    String id,
    FormatType type,
    String label,
    String detail,
    String ext,
    String filename,
    String url, {
    bool recommended = false,
    int? size,
    Map<String, String> headers = const {},
  }) =>
      MediaFormat(
        id: id,
        type: type,
        label: label,
        detail: detail,
        extension: ext,
        filename: sanitizeFilename(filename),
        downloadUrl: url,
        size: size,
        recommended: recommended,
        headers: headers,
      );

  static String _extOf(String url) {
    final m = RegExp(r'\.(jpe?g|png|gif|webp|mp4)(?:\?|$)', caseSensitive: false).firstMatch(Uri.parse(url).path);
    final e = m?.group(1)?.toLowerCase() ?? 'jpg';
    return e == 'jpeg' ? 'jpg' : e;
  }

  static String _unescapeHtml(String s) => s
      .replaceAll('&amp;', '&')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>');

  static Future<_Page> _get(String url, {int maxBytes = 1 << 20}) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15)
      ..userAgent = _ua;
    try {
      final req = await client.getUrl(Uri.parse(url));
      req.headers.set(HttpHeaders.acceptLanguageHeader, 'en-US,en;q=0.9');
      final res = await req.close().timeout(const Duration(seconds: 25));
      if (res.statusCode >= 400) throw HttpException('The site answered ${res.statusCode}.');
      final bytes = <int>[];
      await for (final chunk in res.timeout(const Duration(seconds: 30))) {
        bytes.addAll(chunk);
        if (bytes.length > maxBytes) break;
      }
      final finalUrl = res.redirects.isEmpty ? url : Uri.parse(url).resolveUri(res.redirects.last.location).toString();
      final cookies = res.cookies.map((c) => '${c.name}=${c.value}').join('; ');
      return _Page(utf8.decode(bytes, allowMalformed: true), finalUrl, cookies);
    } finally {
      client.close(force: true);
    }
  }
}

class _Page {
  const _Page(this.body, this.finalUrl, this.cookies);
  final String body;
  final String finalUrl;
  final String cookies;
}
