import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:youtube_explode_dart/youtube_explode_dart.dart';

import '../core/format.dart';
import '../core/platform.dart';
import '../models/media_info.dart';
import 'instagram.dart';
import 'social_extractors.dart';
import 'youtube_clients.dart';

/// A user agent that file hosts treat like a regular browser.
const kUserAgent =
    'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
    '(KHTML, like Gecko) Chrome/131.0 Safari/537.36';

/// Works out what a URL points to and which formats can be downloaded.
///
/// * Desktop with `yt-dlp` installed: any supported video site, every quality.
/// * YouTube everywhere else: built-in extractor (muxed MP4 and audio-only).
/// * Anything else: an HTTP probe for size, range support and filename.
class MediaResolver {
  bool? _ytdlp;
  bool? _ffmpeg;

  Future<bool> get hasYtdlp async =>
      _ytdlp ??= Platforms.isDesktop && await _hasBinary('yt-dlp', '--version');
  Future<bool> get hasFfmpeg async =>
      _ffmpeg ??= Platforms.isDesktop && await _hasBinary('ffmpeg', '-version');

  static bool isYouTube(String url) {
    final u = url.toLowerCase();
    return u.contains('youtube.com/watch') ||
        u.contains('youtu.be/') ||
        u.contains('youtube.com/shorts/') ||
        u.contains('youtube.com/embed/') ||
        u.contains('music.youtube.com/watch');
  }

  static const _videoHosts = [
    'youtube.com', 'youtu.be', 'vimeo.com', 'dailymotion.com', 'twitch.tv',
    'tiktok.com', 'instagram.com', 'facebook.com', 'fb.watch', 'x.com',
    'twitter.com', 'reddit.com', 'soundcloud.com', 'bilibili.com',
  ];

  static bool looksLikeVideoSite(String url) {
    final host = Uri.tryParse(url)?.host.toLowerCase() ?? '';
    return _videoHosts.any((h) => host == h || host.endsWith('.$h'));
  }

  Future<MediaInfo> resolve(String url, {Map<String, String>? headers}) async {
    final uri = Uri.tryParse(url);
    if (uri == null || !(uri.isScheme('http') || uri.isScheme('https'))) {
      throw const FormatException('Enter a valid http or https link.');
    }

    if (looksLikeVideoSite(url) && await hasYtdlp) {
      try {
        return await _resolveWithYtdlp(url);
      } catch (_) {
        // Fall through to the built-in paths below.
      }
    }
    if (isYouTube(url)) return _resolveYouTube(url);

    final site = await SocialExtractors.forSite(url);
    if (site != null) return site;
    if (SocialExtractors.isInstagram(url)) {
      // Instagram only shows posts to signed-in users: read the post with
      // the user's own session from the built-in browser.
      if (InstagramSession.supported) return InstagramExtractor.resolve(url);
      final og = await SocialExtractors.openGraph(url).catchError((_) => null);
      if (og != null) return og;
      throw Exception('Instagram only shows posts to signed-in users. Install yt-dlp to download from Instagram on this computer.');
    }

    final direct = await _probeDirect(url, headers: headers);
    // A web page rather than a file: look for the video or image it shows.
    if (direct.formats.first.type == FormatType.file &&
        (direct.formats.first.detail ?? '').startsWith('text/html')) {
      final og = await SocialExtractors.openGraph(url).catchError((_) => null);
      if (og != null) return og;
      throw Exception('No video or image found on this page.');
    }
    return direct;
  }

  // ── yt-dlp (desktop) ──────────────────────────────────────────────────

  Future<MediaInfo> _resolveWithYtdlp(String url) async {
    final result = await Process.run(
      'yt-dlp',
      ['-J', '--no-playlist', '--no-warnings', url],
      stdoutEncoding: utf8,
    ).timeout(const Duration(seconds: 45));
    if (result.exitCode != 0) {
      throw Exception((result.stderr as String).trim());
    }
    final json = jsonDecode(result.stdout as String) as Map<String, dynamic>;
    final title = (json['title'] as String?) ?? 'video';
    final safeTitle = sanitizeFilename(title, maxLength: 120);
    final merge = await hasFfmpeg;
    final formats = (json['formats'] as List? ?? const [])
        .whereType<Map<String, dynamic>>()
        .toList();

    int sizeOf(Map<String, dynamic> f) =>
        ((f['filesize'] ?? f['filesize_approx'] ?? 0) as num).toInt();

    // Best audio, used to estimate merged sizes.
    Map<String, dynamic>? bestAudio;
    for (final f in formats) {
      if (f['vcodec'] == 'none' && f['acodec'] != 'none') {
        if (bestAudio == null || sizeOf(f) >= sizeOf(bestAudio)) bestAudio = f;
      }
    }

    // One entry per height (and high frame rate), keeping the largest file.
    final byQuality = <String, Map<String, dynamic>>{};
    for (final f in formats) {
      final height = (f['height'] as num?)?.toInt() ?? 0;
      if (f['vcodec'] == 'none' || height == 0) continue;
      if (f['ext'] == 'mhtml') continue;
      final progressive = f['acodec'] != null && f['acodec'] != 'none';
      if (!merge && !progressive) continue;
      final fps = (f['fps'] as num?)?.toInt() ?? 0;
      final key = fps > 30 ? '${height}p$fps' : '${height}p';
      final current = byQuality[key];
      if (current == null || sizeOf(f) > sizeOf(current)) byQuality[key] = f;
    }

    final videoEntries = byQuality.entries.toList()
      ..sort((a, b) {
        final ha = (a.value['height'] as num).toInt();
        final hb = (b.value['height'] as num).toInt();
        if (ha != hb) return hb.compareTo(ha);
        return ((b.value['fps'] ?? 0) as num).compareTo((a.value['fps'] ?? 0) as num);
      });

    final out = <MediaFormat>[];
    for (final e in videoEntries) {
      final f = e.value;
      final height = (f['height'] as num).toInt();
      final fps = (f['fps'] as num?)?.toInt() ?? 0;
      final progressive = f['acodec'] != null && f['acodec'] != 'none';
      final size = sizeOf(f) + (progressive ? 0 : (bestAudio == null ? 0 : sizeOf(bestAudio)));
      final selector = merge
          ? 'bv*[height<=$height]${fps > 30 ? '[fps>30]' : ''}+ba/b[height<=$height]'
          : '${f['format_id']}';
      out.add(MediaFormat(
        id: 'ytdlp-${e.key}',
        type: FormatType.video,
        label: _qualityName(height),
        detail: [
          '${height}p',
          if (fps > 30) '$fps fps',
          merge ? 'MP4' : (f['ext'] as String? ?? '').toUpperCase(),
        ].join(' · '),
        extension: merge ? 'mp4' : (f['ext'] as String? ?? 'mp4'),
        filename: '$safeTitle.${merge ? 'mp4' : (f['ext'] ?? 'mp4')}',
        ytdlpFormat: selector,
        size: size > 0 ? size : null,
        recommended: false,
      ));
    }
    // Recommend the best quality up to Full HD: sharp, but not huge.
    final pick = out.indexWhere((f) {
      final m = RegExp(r'-(\d+)p').firstMatch(f.id);
      return m != null && int.parse(m.group(1)!) <= 1080;
    });
    if (pick >= 0) out[pick] = _recommend(out[pick]);
    if (bestAudio != null) {
      final ext = (bestAudio['ext'] as String?) ?? 'm4a';
      final abr = (bestAudio['abr'] as num?)?.round();
      out.add(MediaFormat(
        id: 'ytdlp-audio',
        type: FormatType.audio,
        label: 'Audio',
        detail: [if (abr != null) '$abr kbps', ext.toUpperCase()].join(' · '),
        extension: ext,
        filename: '$safeTitle.$ext',
        ytdlpFormat: 'ba/b',
        size: sizeOf(bestAudio) > 0 ? sizeOf(bestAudio) : null,
      ));
    }
    if (out.isEmpty) {
      out.add(MediaFormat(
        id: 'ytdlp-best',
        type: FormatType.video,
        label: 'Best available',
        extension: 'mp4',
        filename: '$safeTitle.mp4',
        ytdlpFormat: merge ? 'bv*+ba/b' : 'b',
        recommended: true,
      ));
    }

    // Make sure exactly one option is recommended.
    if (!out.any((f) => f.recommended)) {
      final i = out.indexWhere((f) => f.type == FormatType.video);
      if (i >= 0) out[i] = _recommend(out[i]);
    }

    final dur = (json['duration'] as num?)?.toDouble();
    return MediaInfo(
      sourceUrl: url,
      title: title,
      thumbnail: json['thumbnail'] as String?,
      duration: dur == null ? null : Duration(seconds: dur.round()),
      author: (json['uploader'] ?? json['channel']) as String?,
      isVideoSite: true,
      formats: out,
    );
  }

  // ── YouTube (built-in, all platforms) ─────────────────────────────────

  Future<MediaInfo> _resolveYouTube(String url) async {
    final yt = YoutubeExplode();
    try {
      final video = await yt.videos.get(url);
      // The visionOS client has every quality, with picture and sound in
      // separate files that are merged after download (Android). The default
      // client adds the one ready-made 360p file that plays everywhere.
      final (manifest, vision) = await (
        yt.videos.streams.getManifest(video.id).then<StreamManifest?>((m) => m, onError: (_) => null),
        visionosManifest(yt, video.id),
      ).wait;
      final safeTitle = sanitizeFilename(video.title, maxLength: 120);
      final out = <MediaFormat>[];

      final audioStreams = (vision?.audioOnly.isNotEmpty ?? false)
          ? vision!.audioOnly.toList()
          : (manifest?.audioOnly.toList() ?? <AudioOnlyStreamInfo>[]);
      audioStreams.sort((a, b) => b.bitrate.compareTo(a.bitrate));
      AudioOnlyStreamInfo? bestAudio(StreamContainer c) =>
          audioStreams.where((a) => a.container == c).firstOrNull;

      // HD: one entry per height. H.264 MP4 up to 1080p (plays on every
      // phone), VP9 WebM above that; each paired with matching sound.
      if (Platforms.isAndroid && vision != null) {
        final byHeight = <int, List<VideoOnlyStreamInfo>>{};
        for (final v in vision.videoOnly) {
          byHeight.putIfAbsent(v.videoResolution.height, () => []).add(v);
        }
        final heights = byHeight.keys.where((h) => h > 0).toList()..sort((a, b) => b.compareTo(a));
        for (final h in heights) {
          final options = byHeight[h]!;
          VideoOnlyStreamInfo? pick(bool Function(VideoOnlyStreamInfo) test) =>
              (options.where(test).toList()..sort((a, b) => b.bitrate.compareTo(a.bitrate))).firstOrNull;
          final v = pick((v) => v.container == StreamContainer.mp4 && v.videoCodec.startsWith('avc1')) ??
              pick((v) => v.container == StreamContainer.webM && v.videoCodec.startsWith('vp9'));
          if (v == null) continue;
          final a = bestAudio(v.container);
          if (a == null) continue;
          final ext = v.container == StreamContainer.mp4 ? 'mp4' : 'webm';
          final fps = v.framerate.framesPerSecond > 30 ? ' · ${v.framerate.framesPerSecond.round()} fps' : '';
          out.add(MediaFormat(
            id: 'yt-v-${v.tag}+${a.tag}',
            type: FormatType.video,
            label: _qualityName(h),
            detail: '${h}p$fps · ${ext.toUpperCase()}',
            extension: ext,
            filename: '$safeTitle.$ext',
            downloadUrl: v.url.toString(),
            audioUrl: a.url.toString(),
            size: v.size.totalBytes + a.size.totalBytes,
            acceptsRanges: true,
            recommended: h == 1080 || (h < 1080 && !out.any((f) => f.recommended)),
          ));
        }
      }

      final muxed = (manifest?.muxed.toList() ?? <MuxedStreamInfo>[])
        ..sort((a, b) => b.videoResolution.height.compareTo(a.videoResolution.height));
      for (final s in muxed) {
        final ext = s.container.name;
        out.add(MediaFormat(
          id: 'yt-v-${s.tag}',
          type: FormatType.video,
          label: _qualityName(s.videoResolution.height),
          detail: '${s.qualityLabel} · ${ext.toUpperCase()} · ready to play',
          extension: ext,
          filename: '$safeTitle.$ext',
          downloadUrl: s.url.toString(),
          size: s.size.totalBytes,
          acceptsRanges: true,
          recommended: !out.any((f) => f.recommended),
        ));
      }

      // Every sound-only stream, best first.
      final seenAudio = <String>{};
      for (final s in audioStreams) {
        final ext = s.container.name == 'mp4' ? 'm4a' : s.container.name;
        final kbps = s.bitrate.kiloBitsPerSecond.round();
        if (!seenAudio.add('$ext-$kbps')) continue;
        out.add(MediaFormat(
          id: 'yt-a-${s.tag}',
          type: FormatType.audio,
          label: switch (kbps) { >= 120 => 'High quality', >= 60 => 'Standard', _ => 'Data saver' },
          detail: '$kbps kbps · ${ext.toUpperCase()}${ext == 'webm' ? ' (Opus)' : ' (AAC)'}',
          extension: ext,
          filename: '$safeTitle.$ext',
          downloadUrl: s.url.toString(),
          size: s.size.totalBytes,
          acceptsRanges: true,
        ));
      }

      if (out.isEmpty) throw Exception('No downloadable streams for this video.');
      return MediaInfo(
        sourceUrl: url,
        title: video.title,
        author: video.author,
        duration: video.duration,
        thumbnail: video.thumbnails.highResUrl,
        isVideoSite: true,
        formats: out,
      );
    } finally {
      yt.close(); // releases the HTTP client straight away
    }
  }

  // ── Direct files ──────────────────────────────────────────────────────

  Future<MediaInfo> _probeDirect(String url, {Map<String, String>? headers}) async {
    final probe = await probeUrl(url, headers: headers);
    final kindType = _typeForMime(probe.mimeType, probe.filename);
    return MediaInfo(
      sourceUrl: url,
      title: probe.filename,
      formats: [
        MediaFormat(
          id: 'direct',
          type: kindType,
          label: 'Original file',
          detail: [
            if (probe.mimeType != null) probe.mimeType!,
            if (probe.acceptsRanges) 'Resumable',
          ].join(' · '),
          extension: fileExtension(probe.filename),
          filename: probe.filename,
          downloadUrl: probe.finalUrl,
          size: probe.size,
          acceptsRanges: probe.acceptsRanges,
          recommended: true,
        ),
      ],
    );
  }

  static FormatType _typeForMime(String? mime, String filename) {
    if (mime != null) {
      if (mime.startsWith('video/')) return FormatType.video;
      if (mime.startsWith('audio/')) return FormatType.audio;
      if (mime.startsWith('image/')) return FormatType.image;
    }
    return FormatType.file;
  }

  static String _qualityName(int height) => switch (height) {
        >= 4320 => '8K',
        >= 2160 => '4K Ultra HD',
        >= 1440 => '2K QHD',
        >= 1080 => 'Full HD',
        >= 720 => 'HD',
        >= 480 => 'SD',
        _ => 'Low',
      };

  static MediaFormat _recommend(MediaFormat f) => MediaFormat(
        id: f.id,
        type: f.type,
        label: f.label,
        detail: f.detail,
        extension: f.extension,
        filename: f.filename,
        downloadUrl: f.downloadUrl,
        ytdlpFormat: f.ytdlpFormat,
        size: f.size,
        acceptsRanges: f.acceptsRanges,
        recommended: true,
      );

  static Future<bool> _hasBinary(String name, String arg) async {
    try {
      final r = await Process.run(name, [arg]).timeout(const Duration(seconds: 5));
      return r.exitCode == 0;
    } catch (_) {
      return false;
    }
  }
}

/// Result of probing a direct link.
class ProbeResult {
  const ProbeResult({
    required this.finalUrl,
    required this.filename,
    this.size,
    this.mimeType,
    this.acceptsRanges = false,
  });

  final String finalUrl;
  final String filename;
  final int? size;
  final String? mimeType;
  final bool acceptsRanges;
}

/// HEADs [url] (falling back to a one-byte ranged GET) to learn its size,
/// filename and whether it can be resumed and split into chunks.
Future<ProbeResult> probeUrl(String url, {Map<String, String>? headers}) async {
  final client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 12)
    ..userAgent = kUserAgent;
  try {
    HttpClientResponse response;
    try {
      final req = await client.headUrl(Uri.parse(url));
      headers?.forEach(req.headers.set);
      response = await req.close().timeout(const Duration(seconds: 15));
      await response.drain<void>();
      if (response.statusCode >= 400) throw HttpException('HEAD ${response.statusCode}');
    } catch (_) {
      final req = await client.getUrl(Uri.parse(url));
      headers?.forEach(req.headers.set);
      req.headers.set(HttpHeaders.rangeHeader, 'bytes=0-0');
      response = await req.close().timeout(const Duration(seconds: 15));
      // Only read headers; do not pull the body.
      unawaited(response.listen(null).cancel());
      if (response.statusCode >= 400) {
        throw HttpException('The server answered ${response.statusCode}.');
      }
    }

    final finalUrl = response.redirects.isNotEmpty
        ? response.redirects.last.location.toString()
        : url;
    final resolvedUrl = Uri.parse(url).resolve(finalUrl).toString();

    int? size;
    final contentRange = response.headers.value(HttpHeaders.contentRangeHeader);
    if (contentRange != null && contentRange.contains('/')) {
      size = int.tryParse(contentRange.split('/').last.trim());
    } else if (response.contentLength > 0) {
      size = response.contentLength;
    }
    final acceptsRanges = response.statusCode == 206 ||
        (response.headers.value(HttpHeaders.acceptRangesHeader) ?? '')
            .toLowerCase()
            .contains('bytes');

    final mime = response.headers.contentType?.mimeType;
    var filename = _filenameFromDisposition(
            response.headers.value('content-disposition')) ??
        filenameFromUrl(resolvedUrl);
    if (fileExtension(filename).isEmpty && mime != null) {
      final ext = _extensionForMime(mime);
      if (ext != null) filename = '$filename.$ext';
    }
    return ProbeResult(
      finalUrl: resolvedUrl,
      filename: sanitizeFilename(filename),
      size: size,
      mimeType: mime,
      acceptsRanges: acceptsRanges && size != null && size > 0,
    );
  } finally {
    client.close(force: true);
  }
}

String? _filenameFromDisposition(String? header) {
  if (header == null) return null;
  final star = RegExp(r"filename\*\s*=\s*(?:UTF-8|utf-8)''([^;]+)").firstMatch(header);
  if (star != null) return Uri.decodeComponent(star.group(1)!.trim());
  final plain = RegExp(r'filename\s*=\s*"?([^";]+)"?').firstMatch(header);
  return plain?.group(1)?.trim();
}

String? _extensionForMime(String mime) => const {
      'video/mp4': 'mp4',
      'video/webm': 'webm',
      'audio/mpeg': 'mp3',
      'audio/mp4': 'm4a',
      'image/jpeg': 'jpg',
      'image/png': 'png',
      'image/webp': 'webp',
      'application/pdf': 'pdf',
      'application/zip': 'zip',
      'application/vnd.android.package-archive': 'apk',
      'text/html': 'html',
      'text/plain': 'txt',
      'application/json': 'json',
    }[mime];
