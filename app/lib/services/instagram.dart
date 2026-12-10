import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import 'package:flutter/widgets.dart' show Size;

import '../core/format.dart';
import '../models/media_info.dart';

/// Thrown when an Instagram link needs the user to sign in first.
class InstagramSignInRequired implements Exception {
  const InstagramSignInRequired([this.expired = false]);

  /// True when the user was signed in but Instagram no longer accepts it.
  final bool expired;

  @override
  String toString() => expired
      ? 'Your Instagram sign-in has expired. Sign in again to download this post.'
      : 'This post is not public. If you follow this account, sign in to Instagram to download it.';
}

/// The user's own Instagram session, kept in grabby's built-in browser.
///
/// The user signs in on instagram.com inside a web view. grabby then opens
/// post pages with that browser's cookies, exactly as the signed-in browser
/// would, and reads the media the page includes. The session cookie never
/// leaves the device and is never stored with downloads.
class InstagramSession {
  InstagramSession._();

  static final _home = WebUri('https://www.instagram.com/');

  /// Whether this platform has the built-in browser needed to sign in.
  static bool get supported => Platform.isAndroid || Platform.isIOS || Platform.isMacOS;

  static Future<List<Cookie>> _cookies() async {
    if (!supported) return const [];
    try {
      return await CookieManager.instance().getCookies(url: _home);
    } catch (_) {
      return const [];
    }
  }

  static Future<bool> get isSignedIn async =>
      (await _cookies()).any((c) => c.name == 'sessionid' && '${c.value}'.isNotEmpty);

  /// The signed-in username, when Instagram has told the browser.
  static Future<String?> get username async {
    final id = (await _cookies()).where((c) => c.name == 'ds_user_id').firstOrNull;
    return id == null ? null : '${id.value}';
  }

  static Future<String?> cookieHeader() async {
    final cookies = await _cookies();
    if (!cookies.any((c) => c.name == 'sessionid')) return null;
    return cookies.map((c) => '${c.name}=${c.value}').join('; ');
  }

  static Future<void> signOut() async {
    if (!supported) return;
    final cm = CookieManager.instance();
    for (final domain in ['.instagram.com', 'www.instagram.com', 'instagram.com']) {
      await cm.deleteCookies(url: _home, domain: domain).catchError((_) => false);
    }
  }

  static String? _ua;
  static Future<String> userAgent() async {
    if (_ua != null) return _ua!;
    try {
      _ua = await InAppWebViewController.getDefaultUserAgent();
    } catch (_) {
      _ua = 'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0 Mobile Safari/537.36';
    }
    return _ua!;
  }
}

/// Reads an Instagram post, reel or carousel with the user's own session.
class InstagramExtractor {
  InstagramExtractor._();

  static final _code = RegExp(r'instagram\.com/(?:[\w.]+/)?(?:p|reel|reels|tv)/([\w-]+)');

  static String? shortcode(String url) => _code.firstMatch(url)?.group(1);

  static Future<MediaInfo> resolve(String url) async {
    final code = shortcode(url);
    if (code == null) {
      throw const FormatException('Open a post or reel and share that link. Profiles and stories are not supported.');
    }

    // Public posts: read Instagram's own embed player, no sign-in needed.
    InstagramEmbed? embed;
    try {
      embed = await InstagramEmbed.render(code);
    } catch (_) {
      // Network trouble or no built-in browser; try the session below.
    }
    if (embed != null && embed.media.isNotEmpty) return embed.toMediaInfo(url, code);

    // Not public (or the embed failed): fall back to the user's session, if any.
    final cookies = await InstagramSession.cookieHeader();
    if (cookies == null) {
      if (embed == null) throw Exception('Could not open this Instagram post. Check your connection and try again.');
      throw const InstagramSignInRequired();
    }

    final html = await _page('https://www.instagram.com/p/$code/', cookies);
    final item = findMedia(html, code);
    if (item == null) {
      if (html.contains('"viewerId":null') || html.contains('/accounts/login')) {
        throw const InstagramSignInRequired(true);
      }
      throw Exception('Instagram did not include this post. It may be private, deleted or from an account you cannot see.');
    }
    return parseMedia(item, url);
  }

  static Future<String> _page(String url, String cookies) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15)
      ..userAgent = await InstagramSession.userAgent();
    try {
      final req = await client.getUrl(Uri.parse(url));
      req.followRedirects = false;
      req.headers
        ..set(HttpHeaders.cookieHeader, cookies)
        ..set(HttpHeaders.acceptHeader, 'text/html,application/xhtml+xml')
        ..set(HttpHeaders.acceptLanguageHeader, 'en-US,en;q=0.9');
      final res = await req.close().timeout(const Duration(seconds: 25));
      if (res.isRedirect) {
        final to = res.headers.value(HttpHeaders.locationHeader) ?? '';
        await res.drain<void>();
        if (to.contains('/accounts/login') || to.contains('/challenge')) throw const InstagramSignInRequired(true);
        throw Exception('Instagram moved this post. Open it in Instagram and share it again.');
      }
      if (res.statusCode == 404) {
        await res.drain<void>();
        throw Exception('This Instagram post was deleted or is not available.');
      }
      if (res.statusCode >= 400) {
        await res.drain<void>();
        throw HttpException('Instagram answered ${res.statusCode}. Try again in a moment.');
      }
      return await res.transform(utf8.decoder).join().timeout(const Duration(seconds: 30));
    } finally {
      client.close(force: true);
    }
  }

  static final _jsonScript = RegExp(r'<script type="application/json"[^>]*>(.*?)</script>', dotAll: true);

  /// Finds the media item for [code] in the JSON blocks of a post page.
  static Map<String, dynamic>? findMedia(String html, String code) {
    for (final m in _jsonScript.allMatches(html)) {
      final text = m.group(1)!;
      if (!text.contains(code) || !(text.contains('video_versions') || text.contains('image_versions2'))) continue;
      try {
        final hit = _search(jsonDecode(text), code, 0);
        if (hit != null) return hit;
      } catch (_) {
        // Not JSON we understand; try the next block.
      }
    }
    return null;
  }

  static Map<String, dynamic>? _search(Object? node, String code, int depth) {
    if (depth > 40) return null;
    if (node is Map) {
      if (node['code'] == code && (node.containsKey('image_versions2') || node.containsKey('carousel_media'))) {
        return node.cast<String, dynamic>();
      }
      for (final v in node.values) {
        final hit = _search(v, code, depth + 1);
        if (hit != null) return hit;
      }
    } else if (node is List) {
      for (final v in node) {
        final hit = _search(v, code, depth + 1);
        if (hit != null) return hit;
      }
    }
    return null;
  }

  static Map? _largest(Object? list) {
    if (list is! List || list.isEmpty) return null;
    Map? best;
    var area = -1;
    for (final e in list.whereType<Map>()) {
      final a = ((e['width'] as num?) ?? 0).toInt() * ((e['height'] as num?) ?? 0).toInt();
      if (a > area && e['url'] is String) {
        area = a;
        best = e;
      }
    }
    return best;
  }

  static const _headers = {'Referer': 'https://www.instagram.com/'};

  /// Turns one Instagram media item into download choices.
  static MediaInfo parseMedia(Map<String, dynamic> item, String url) {
    final user = (item['user'] as Map?)?['username'] as String? ?? 'instagram';
    final caption = ((item['caption'] as Map?)?['text'] as String?)?.trim() ?? '';
    final firstLine = caption.split('\n').first.trim();
    final title = firstLine.isEmpty ? 'Instagram post by @$user' : firstLine;
    final base = sanitizeFilename('$user - ${firstLine.isEmpty ? item['code'] : firstLine}', maxLength: 90);

    final parts = <Map>[
      if (item['carousel_media'] is List) ...(item['carousel_media'] as List).whereType<Map>() else item,
    ];
    final videos = parts.where((p) => _largest(p['video_versions']) != null).length;
    final photos = parts.length - videos;
    final formats = <MediaFormat>[];
    var v = 0, p = 0;

    for (final part in parts) {
      final video = _largest(part['video_versions']);
      if (video != null) {
        v++;
        final vw = (video['width'] as num?)?.toInt(), vh = (video['height'] as num?)?.toInt();
        // Name quality by the shorter side: a vertical 720×1280 reel is 720p.
        final h = vw != null && vh != null ? (vw < vh ? vw : vh) : vh;
        formats.add(MediaFormat(
          id: 'video$v',
          type: FormatType.video,
          label: videos == 1 ? (h != null ? '${h}p' : 'Video') : 'Video $v',
          detail: videos == 1 ? 'MP4' : (h != null ? '${h}p · MP4' : 'MP4'),
          extension: 'mp4',
          filename: sanitizeFilename(videos == 1 ? '$base.mp4' : '$base $v.mp4'),
          downloadUrl: video['url'] as String,
          recommended: v == 1,
          headers: _headers,
        ));
        continue;
      }
      final image = _largest((part['image_versions2'] as Map?)?['candidates']);
      if (image == null) continue;
      p++;
      final w = (image['width'] as num?)?.toInt(), h = (image['height'] as num?)?.toInt();
      formats.add(MediaFormat(
        id: 'img$p',
        type: FormatType.image,
        label: photos == 1 ? 'Photo' : 'Photo $p',
        detail: w != null && h != null ? '$w×$h · JPG' : 'JPG',
        extension: 'jpg',
        filename: sanitizeFilename(photos == 1 ? '$base.jpg' : '$base $p.jpg'),
        downloadUrl: image['url'] as String,
        recommended: videos == 0 && p == 1,
        headers: _headers,
      ));
    }

    // Reels carry their sound as a separate audio file.
    final clips = item['clips_metadata'] as Map?;
    final sound = (clips?['original_sound_info'] as Map?) ??
        ((clips?['music_info'] as Map?)?['music_asset_info'] as Map?);
    final audio = sound?['progressive_download_url'] as String?;
    if (audio != null && audio.isNotEmpty) {
      final name = (sound?['original_audio_title'] as String?) ?? (sound?['title'] as String?) ?? 'Original audio';
      formats.add(MediaFormat(
        id: 'audio',
        type: FormatType.audio,
        label: name,
        detail: 'M4A',
        extension: 'm4a',
        filename: sanitizeFilename('${sanitizeFilename(name, maxLength: 80)}.m4a'),
        downloadUrl: audio,
        headers: _headers,
      ));
    }
    if (formats.isEmpty) throw const FormatException('Nothing to download in this Instagram post.');

    final cover = _largest((parts.first['image_versions2'] as Map?)?['candidates']);
    final secs = (item['video_duration'] as num?) ?? (parts.first['video_duration'] as num?);
    return MediaInfo(
      sourceUrl: url,
      title: title,
      author: '@$user · Instagram',
      thumbnail: cover?['url'] as String?,
      duration: secs != null ? Duration(milliseconds: (secs * 1000).round()) : null,
      isVideoSite: true,
      formats: formats,
    );
  }
}

/// One photo or video shown by the public embed.
class EmbedMedia {
  const EmbedMedia(this.isVideo, this.url, [this.poster]);
  final bool isVideo;
  final String url;
  final String? poster;
}

/// What Instagram's public embed player shows for a post.
class InstagramEmbed {
  InstagramEmbed({required this.media, this.user, this.caption});

  final List<EmbedMedia> media;
  final String? user;
  final String? caption;

  /// Reads the visible post out of the rendered embed page.
  static const _snapshot = r'''
(() => {
  const big = (img) => {
    const ss = img.getAttribute('srcset');
    let best = img.currentSrc || img.src, w = -1;
    if (ss) for (const part of ss.split(',')) {
      const [u, d] = part.trim().split(/\s+/);
      const n = parseInt(d) || 0;
      if (u && n > w) { w = n; best = u; }
    }
    return best;
  };
  const videos = [], images = [];
  document.querySelectorAll('video').forEach(v => {
    const src = v.currentSrc || v.src || (v.querySelector('source') || {}).src;
    if (src && src.startsWith('http')) videos.push({v: true, url: src, poster: v.poster || null});
  });
  document.querySelectorAll('img.EmbeddedMediaImage').forEach(i => {
    const u = big(i);
    if (u && u.startsWith('http')) images.push({v: false, url: u});
  });
  const user = ((document.querySelector('.CaptionUsername, .UsernameText') || {}).textContent || '').trim();
  let caption = '';
  const cap = document.querySelector('.Caption');
  if (cap) {
    const c = cap.cloneNode(true);
    c.querySelectorAll('.CaptionUsername, .CaptionComments').forEach(e => e.remove());
    // A detached copy has no layout, so turn line breaks into text first.
    c.querySelectorAll('br').forEach(b => b.replaceWith('\n'));
    caption = c.textContent.replace(/\n?View all [\d,.]+ comments?\s*$/i, '').trim();
  }
  const next = document.querySelector('button[aria-label="Next"], [aria-label="Next"], .coreSpriteRightChevron');
  const text = document.body ? document.body.innerText : '';
  return JSON.stringify({
    media: videos.length ? videos : images,
    user, caption,
    hasNext: !!next,
    gone: /isn.t available|unavailable|removed|private/i.test(text) && !videos.length && !images.length,
  });
})()
''';

  static const _next = r'''
(() => {
  const n = document.querySelector('button[aria-label="Next"], [aria-label="Next"], .coreSpriteRightChevron');
  if (!n) return false;
  (n.closest('button') || n).click();
  return true;
})()
''';

  /// Opens the public embed for [code] in a hidden browser and reads it.
  /// Returns an empty result when the post is not public.
  static Future<InstagramEmbed> render(String code) async {
    final loaded = Completer<void>();
    final view = HeadlessInAppWebView(
      initialSize: const Size(420, 820),
      initialUrlRequest: URLRequest(url: WebUri('https://www.instagram.com/p/$code/embed/captioned/')),
      initialSettings: InAppWebViewSettings(mediaPlaybackRequiresUserGesture: true),
      onLoadStop: (_, _) {
        if (!loaded.isCompleted) loaded.complete();
      },
      onReceivedError: (_, request, error) {
        if (request.isForMainFrame == true && !loaded.isCompleted) loaded.completeError(Exception(error.description));
      },
    );
    await view.run();
    try {
      await loaded.future.timeout(const Duration(seconds: 25));
      final controller = view.webViewController!;
      Future<Map<String, dynamic>?> snap() async {
        final r = await controller.evaluateJavascript(source: _snapshot);
        return r is String ? jsonDecode(r) as Map<String, dynamic> : null;
      }

      // The player draws itself after the page loads: wait for the media.
      Map<String, dynamic>? data;
      for (var i = 0; i < 30; i++) {
        data = await snap();
        if (data != null && ((data['media'] as List).isNotEmpty || data['gone'] == true)) break;
        await Future<void>.delayed(const Duration(milliseconds: 400));
      }
      if (data == null) return InstagramEmbed(media: const []);

      final seen = <String>{};
      final media = <EmbedMedia>[];
      void collect(Map<String, dynamic> d) {
        for (final m in (d['media'] as List).cast<Map>()) {
          final url = m['url'] as String;
          if (seen.add(url.split('?').first)) media.add(EmbedMedia(m['v'] == true, url, m['poster'] as String?));
        }
      }

      collect(data);
      // Carousels show one slide at a time: step through them.
      for (var i = 0; i < 20 && data!['hasNext'] == true; i++) {
        if (await controller.evaluateJavascript(source: _next) != true) break;
        await Future<void>.delayed(const Duration(milliseconds: 700));
        data = await snap();
        if (data == null) break;
        collect(data);
      }
      final user = (data?['user'] as String?)?.trim();
      final caption = (data?['caption'] as String?)?.trim();
      return InstagramEmbed(
        media: media,
        user: user == null || user.isEmpty ? null : user,
        caption: caption == null || caption.isEmpty ? null : caption,
      );
    } finally {
      await view.dispose();
    }
  }

  static const _headers = {'Referer': 'https://www.instagram.com/'};

  /// Quality and length, from the details Instagram puts in video links.
  static (int?, int?) _videoMeta(String url) {
    final efg = Uri.tryParse(url)?.queryParameters['efg'];
    if (efg == null) return (null, null);
    try {
      final json = utf8.decode(base64.decode(base64.normalize(efg.replaceAll('-', '+').replaceAll('_', '/'))));
      final tag = RegExp(r'"vencode_tag":"[^"]*?\.(\d{3,4})\.').firstMatch(json)?.group(1);
      final secs = RegExp(r'"duration_s":(\d+)').firstMatch(json)?.group(1);
      return (tag != null ? int.parse(tag) : null, secs != null ? int.parse(secs) : null);
    } catch (_) {
      return (null, null);
    }
  }

  MediaInfo toMediaInfo(String url, String code) {
    final who = user ?? 'instagram';
    final firstLine = (caption ?? '').split('\n').first.trim();
    final title = firstLine.isEmpty ? 'Instagram post by @$who' : firstLine;
    final base = sanitizeFilename('$who - ${firstLine.isEmpty ? code : firstLine}', maxLength: 90);
    final videos = media.where((m) => m.isVideo).length;
    final photos = media.length - videos;
    final formats = <MediaFormat>[];
    var v = 0, p = 0;
    int? duration;
    for (final m in media) {
      if (m.isVideo) {
        v++;
        final (q, secs) = _videoMeta(m.url);
        duration ??= secs;
        formats.add(MediaFormat(
          id: 'video$v',
          type: FormatType.video,
          label: videos == 1 ? (q != null ? '${q}p' : 'Video') : 'Video $v',
          detail: videos == 1 ? 'MP4 with sound' : (q != null ? '${q}p · MP4' : 'MP4'),
          extension: 'mp4',
          filename: sanitizeFilename(videos == 1 ? '$base.mp4' : '$base $v.mp4'),
          downloadUrl: m.url,
          recommended: v == 1,
          headers: _headers,
        ));
      } else {
        p++;
        formats.add(MediaFormat(
          id: 'img$p',
          type: FormatType.image,
          label: photos == 1 ? 'Photo' : 'Photo $p',
          detail: 'Full size · JPG',
          extension: 'jpg',
          filename: sanitizeFilename(photos == 1 ? '$base.jpg' : '$base $p.jpg'),
          downloadUrl: m.url,
          recommended: videos == 0 && p == 1,
          headers: _headers,
        ));
      }
    }
    final first = media.first;
    return MediaInfo(
      sourceUrl: url,
      title: title,
      author: '@$who · Instagram',
      thumbnail: first.isVideo ? first.poster : first.url,
      duration: duration != null ? Duration(seconds: duration) : null,
      isVideoSite: true,
      formats: formats,
    );
  }
}
