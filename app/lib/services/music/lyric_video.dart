import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

import '../youtube_clients.dart';
import 'lyrics.dart';
import 'track.dart';

/// Short lyric videos with the song's sound, for a WhatsApp status or a
/// chat. Android only: frames are drawn and encoded on the phone.
class LyricVideoService {
  LyricVideoService._();

  static const _channel = MethodChannel('grabby/lyricvideo');

  static bool get supported => debugSupported ?? (!kIsWeb && Platform.isAndroid);

  /// Shows the video option off Android, for the README's rendered screens.
  static bool? debugSupported;

  /// Statuses take clips of up to 30 seconds without cutting them.
  static const maxLength = Duration(seconds: 30);

  /// Start and end of a clip of the timed lines [first]..[last] of [all]:
  /// from just before the first line until the next one starts.
  static (Duration, Duration) span(List<LyricLine> all, int first, int last) {
    final lead = const Duration(milliseconds: 300);
    final start = all[first].at > lead ? all[first].at - lead : Duration.zero;
    final lastAt = all[last].at;
    var end = last + 1 < all.length ? all[last + 1].at : lastAt + const Duration(seconds: 5);
    // A long instrumental after the quote is not worth waiting through.
    if (end - lastAt > const Duration(seconds: 8)) end = lastAt + const Duration(seconds: 8);
    end += const Duration(milliseconds: 400);
    if (end - start > maxLength) end = start + maxLength;
    if (end - start < const Duration(seconds: 3)) end = start + const Duration(seconds: 3);
    return (start, end);
  }

  /// The song as an AAC file the video can take its sound from: the
  /// downloaded file when there is one, otherwise fetched from YouTube.
  static Future<String?> audioFor(Track track, {String? localFile, void Function(double)? onProgress}) async {
    bool aac(String p) => RegExp(r'\.(m4a|mp4|m4v|aac|mov)$', caseSensitive: false).hasMatch(p);
    if (localFile != null && aac(localFile) && File(localFile).existsSync()) return localFile;
    if (track.source == TrackSource.file) return aac(track.ref) && File(track.ref).existsSync() ? track.ref : null;
    if (!track.isYouTube) return null;

    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/clip-audio-${track.ref}.m4a');
    if (file.existsSync() && file.lengthSync() > 0) return file.path;

    final yt = YoutubeExplode();
    final client = HttpClient();
    final part = File('${file.path}.part');
    try {
      final streams = await youtubeAudioStreams(yt, VideoId(track.ref));
      final mp4 = streams.where((s) => s.container == StreamContainer.mp4).toList()
        ..sort((a, b) => b.bitrate.compareTo(a.bitrate));
      if (mp4.isEmpty) return null;
      final stream = mp4.first;
      final size = stream.size.totalBytes;
      // In 2 MB ranges: YouTube throttles one long request.
      final sink = part.openWrite();
      try {
        var from = 0;
        while (true) {
          final req = await client.getUrl(stream.url)
            ..headers.set('Range', 'bytes=$from-${from + 2 * 1024 * 1024 - 1}');
          final res = await req.close();
          if (res.statusCode >= 400) throw HttpException('HTTP ${res.statusCode}');
          var got = 0;
          await for (final b in res) {
            got += b.length;
            sink.add(b);
          }
          from += got;
          if (size > 0) onProgress?.call((from / size).clamp(0.0, 1.0));
          final total = int.tryParse(res.headers.value('content-range')?.split('/').last ?? '') ?? size;
          if (got == 0 || res.statusCode == 200 || from >= total) break;
        }
      } finally {
        await sink.close();
      }
      await part.rename(file.path);
      return file.path;
    } finally {
      client.close(force: true);
      yt.close();
      if (part.existsSync()) part.deleteSync();
    }
  }

  /// Makes the video and returns its path.
  ///
  /// [lines] are the lines to show (the quote and the lines around it, and
  /// the line after, which ends the quote); [focusFirst]..[focusLast] are the
  /// quote's lines among them, the only ones highlighted;
  /// [background] a PNG of the card without lyrics, [area] where the lyrics
  /// go as fractions of the frame.
  static Future<String> make({
    required String title,
    required List<LyricLine> lines,
    required int focusFirst,
    required int focusLast,
    required Duration start,
    required Duration end,
    required String background,
    required String? audio,
    required int width,
    required int height,
    required Rect area,
    void Function(double)? onProgress,
  }) async {
    final dir = await getTemporaryDirectory();
    final safe = title.replaceAll(RegExp(r'[^\w\- ]+'), '').trim();
    final out = '${dir.path}/lyrics ${safe.isEmpty ? 'clip' : safe}.mp4';
    final old = File(out);
    if (old.existsSync()) old.deleteSync();
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'progress') onProgress?.call((call.arguments as num).toDouble());
    });
    try {
      await _channel.invokeMethod<bool>('make', {
        'lines': [for (final l in lines) {'at': l.at.inMilliseconds, 'text': l.text}],
        'focusFirst': focusFirst,
        'focusLast': focusLast,
        'start': start.inMilliseconds,
        'end': end.inMilliseconds,
        'background': background,
        'audio': audio,
        'out': out,
        'width': width,
        'height': height,
        'area': [area.left, area.top, area.right, area.bottom],
      });
    } finally {
      _channel.setMethodCallHandler(null);
    }
    return out;
  }
}
