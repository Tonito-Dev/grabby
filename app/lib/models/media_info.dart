/// What the resolver learned about a URL before downloading it.
class MediaInfo {
  const MediaInfo({
    required this.sourceUrl,
    required this.title,
    required this.formats,
    this.thumbnail,
    this.duration,
    this.author,
    this.isVideoSite = false,
  });

  final String sourceUrl;
  final String title;
  final String? thumbnail;
  final Duration? duration;
  final String? author;
  final bool isVideoSite;
  final List<MediaFormat> formats;
}

enum FormatType { video, audio, image, file }

/// One downloadable choice, such as "1080p MP4" or "Audio M4A 128 kbps".
class MediaFormat {
  const MediaFormat({
    required this.id,
    required this.type,
    required this.label,
    required this.extension,
    required this.filename,
    this.downloadUrl,
    this.ytdlpFormat,
    this.size,
    this.detail,
    this.acceptsRanges = false,
    this.recommended = false,
    this.headers = const {},
    this.audioUrl,
  });

  final String id;
  final FormatType type;

  /// Primary label, such as "1080p" or "128 kbps".
  final String label;

  /// Secondary detail, such as "60 fps · H.264".
  final String? detail;
  final String extension;
  final String filename;

  /// Direct URL for the native engine. Null when [ytdlpFormat] is used.
  final String? downloadUrl;

  /// yt-dlp format selector for the desktop yt-dlp engine.
  final String? ytdlpFormat;

  /// Size in bytes, if known.
  final int? size;
  final bool acceptsRanges;
  final bool recommended;

  /// Request headers the host needs (cookies, referer), if any.
  final Map<String, String> headers;

  /// Separate audio track merged into the video after download (HD YouTube).
  final String? audioUrl;
}
