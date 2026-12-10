import 'package:audio_service/audio_service.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart' show Video;

import '../../models/download_item.dart';

enum TrackSource { file, youtube }

/// Something the music player can play: a downloaded file or a YouTube song.
class Track {
  const Track({
    required this.source,
    required this.ref,
    required this.title,
    this.artist,
    this.artwork,
    this.duration,
  });

  final TrackSource source;

  /// File path for downloads, video id for YouTube.
  final String ref;
  final String title;
  final String? artist;
  final String? artwork;
  final Duration? duration;

  String get id => '${source.name}:$ref';
  bool get isYouTube => source == TrackSource.youtube;
  String? get watchUrl => isYouTube ? 'https://www.youtube.com/watch?v=$ref' : null;

  /// Square album art from YouTube Music, when the song has it; otherwise
  /// the video's thumbnail. Small for lists, large for Now Playing.
  bool get _albumArt => artwork != null && artwork!.contains('googleusercontent.com');
  String _albumArtAt(int px) => artwork!.replaceFirst(RegExp(r'=w\d+-h\d+.*$'), '=w$px-h$px-l90-rj');

  String? get thumb => _albumArt ? _albumArtAt(226) : (isYouTube ? 'https://i.ytimg.com/vi/$ref/mqdefault.jpg' : artwork);
  String? get cover => _albumArt ? _albumArtAt(720) : (isYouTube ? 'https://i.ytimg.com/vi/$ref/maxresdefault.jpg' : artwork);

  MediaItem toMediaItem() => MediaItem(
        id: id,
        title: title,
        artist: artist,
        duration: duration,
        // The lock screen and notification show this.
        artUri: _albumArt
            ? Uri.tryParse(_albumArtAt(544))
            : isYouTube
                ? Uri.tryParse('https://i.ytimg.com/vi/$ref/hqdefault.jpg')
                : (artwork == null ? null : Uri.tryParse(artwork!)),
        extras: {'source': source.name, 'ref': ref},
      );

  static Track? fromMediaItem(MediaItem? m) {
    if (m == null) return null;
    final source = TrackSource.values.asNameMap()[m.extras?['source']];
    final ref = m.extras?['ref'] as String?;
    if (source == null || ref == null) return null;
    return Track(
      source: source,
      ref: ref,
      title: m.title,
      artist: m.artist,
      artwork: m.artUri?.toString(),
      duration: m.duration,
    );
  }

  factory Track.fromDownload(DownloadItem item) {
    final host = Uri.tryParse(item.sourceUrl)?.host.replaceFirst('www.', '');
    return Track(
      source: TrackSource.file,
      ref: item.filePath!,
      title: item.title,
      artist: host == null || host.isEmpty ? 'Downloaded' : host,
      artwork: item.thumbnail,
    );
  }

  factory Track.fromVideo(Video v) {
    final (artist, title) = cleanSongTitle(v.title, v.author);
    return Track(
      source: TrackSource.youtube,
      ref: v.id.value,
      title: title,
      artist: artist,
      artwork: 'https://i.ytimg.com/vi/${v.id.value}/hqdefault.jpg',
      duration: v.duration,
    );
  }

  @override
  bool operator ==(Object other) => other is Track && other.id == id;

  @override
  int get hashCode => id.hashCode;
}

final _noise = RegExp(
  r'\s*[\(\[]\s*(?:official\s*)?(?:music\s*)?(?:video|audio|lyrics?|lyric video|visuali[sz]er|hd|hq|4k|mv)[^\)\]]*[\)\]]'
  r'|\s*\|\s*(?:official\s*)?(?:music\s*)?(?:video|audio|lyrics?|visuali[sz]er)\b.*$',
  caseSensitive: false,
);

/// "AdeleVEVO", "Adele - Hello (Official Music Video)" → ("Adele", "Hello").
(String artist, String title) cleanSongTitle(String rawTitle, String channel) {
  var title = rawTitle.replaceAll(_noise, '').trim();
  var artist = channel.replaceAll(RegExp(r'VEVO$|\s*-\s*Topic$', caseSensitive: false), '').trim();
  final dash = RegExp(r'\s+[-–—]\s+').firstMatch(title);
  if (dash != null && dash.start > 0) {
    artist = title.substring(0, dash.start).trim();
    title = title.substring(dash.end).trim();
  }
  if (title.isEmpty) title = rawTitle;
  return (artist, title);
}
