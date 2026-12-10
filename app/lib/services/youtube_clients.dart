import 'package:youtube_explode_dart/youtube_explode_dart.dart';

/// YouTube's visionOS client. Its audio links download all the way through,
/// while the library's default client is now cut off after the first ~500 KB.
/// Not in youtube_explode_dart 3.1.0 yet (upstream PR #390).
const visionosClient = YoutubeApiClient({
  'context': {
    'client': {
      'clientName': 'VISIONOS',
      'clientVersion': '1.02',
      'deviceMake': 'Apple',
      'deviceModel': 'RealityDevice17,1',
      'userAgent':
          'Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15',
      'osName': 'visionOS',
      'osVersion': '26.5.23O471',
      'hl': 'en',
      'timeZone': 'UTC',
      'utcOffsetMinutes': 0,
    },
  },
}, 'https://www.youtube.com/youtubei/v1/player?prettyPrint=false');

/// The visionOS client's manifest (every quality, picture and sound as
/// separate files), or null if YouTube refuses it.
Future<StreamManifest?> visionosManifest(YoutubeExplode yt, VideoId videoId) async {
  try {
    return await yt.videos.streams
        .getManifest(videoId, ytClients: [visionosClient])
        .timeout(const Duration(seconds: 25));
  } catch (_) {
    return null;
  }
}

/// Audio-only streams for [videoId], from the visionOS client first and the
/// library default if that fails or has none.
Future<List<AudioOnlyStreamInfo>> youtubeAudioStreams(YoutubeExplode yt, VideoId videoId) async {
  final m = await visionosManifest(yt, videoId);
  if (m != null && m.audioOnly.isNotEmpty) return m.audioOnly.toList();
  final d = await yt.videos.streams.getManifest(videoId).timeout(const Duration(seconds: 25));
  return d.audioOnly.toList();
}
