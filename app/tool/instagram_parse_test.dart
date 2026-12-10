import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:grabby/models/media_info.dart';
import 'package:grabby/services/instagram.dart';

/// Wraps [item] the way a signed-in post page embeds it.
String page(Map<String, dynamic> item) {
  final data = {
    'require': [
      [
        'ScheduledServerJS',
        'handle',
        null,
        [
          {
            '__bbox': {
              'result': {
                'data': {
                  'xdt_api__v1__media__shortcode__web_info': {
                    'items': [item],
                  },
                },
              },
            },
          },
        ],
      ],
    ],
  };
  return '<html><script type="application/json" data-sjs>{"other":1}</script>'
      '<script type="application/json" data-content-len="9" data-sjs>${jsonEncode(data)}</script></html>';
}

Map<String, dynamic> image(int w, int h, String url) => {'width': w, 'height': h, 'url': url};

void main() {
  test('shortcode from post, reel and user-prefixed links', () {
    expect(InstagramExtractor.shortcode('https://www.instagram.com/p/C1abc_-9/?igsh=x'), 'C1abc_-9');
    expect(InstagramExtractor.shortcode('https://instagram.com/reel/DEF123/'), 'DEF123');
    expect(InstagramExtractor.shortcode('https://www.instagram.com/someone/p/XYZ/'), 'XYZ');
    expect(InstagramExtractor.shortcode('https://www.instagram.com/someone/'), isNull);
  });

  test('reel: best video, cover and original sound', () {
    final item = {
      'code': 'REEL1',
      'media_type': 2,
      'user': {'username': 'cats'},
      'caption': {'text': 'Morning zoomies\n#cat'},
      'video_duration': 12.4,
      'image_versions2': {
        'candidates': [image(320, 568, 'https://cdn/small.jpg'), image(1080, 1920, 'https://cdn/cover.jpg')],
      },
      'video_versions': [image(480, 852, 'https://cdn/480.mp4'), image(720, 1280, 'https://cdn/720.mp4')],
      'clips_metadata': {
        'original_sound_info': {'original_audio_title': 'Original audio', 'progressive_download_url': 'https://cdn/a.m4a'},
      },
    };
    final found = InstagramExtractor.findMedia(page(item), 'REEL1');
    expect(found, isNotNull);
    final info = InstagramExtractor.parseMedia(found!, 'https://www.instagram.com/reel/REEL1/');
    expect(info.title, 'Morning zoomies');
    expect(info.author, '@cats · Instagram');
    expect(info.thumbnail, 'https://cdn/cover.jpg');
    expect(info.duration, const Duration(milliseconds: 12400));
    final video = info.formats.firstWhere((f) => f.type == FormatType.video);
    expect(video.downloadUrl, 'https://cdn/720.mp4');
    expect(video.label, '720p');
    expect(video.recommended, isTrue);
    expect(video.headers.containsKey('Cookie'), isFalse, reason: 'the session must never be stored with downloads');
    expect(info.formats.where((f) => f.type == FormatType.image), isEmpty);
    expect(info.formats.singleWhere((f) => f.type == FormatType.audio).downloadUrl, 'https://cdn/a.m4a');
  });

  test('carousel: photos and videos are kept apart', () {
    final item = {
      'code': 'CAR1',
      'media_type': 8,
      'user': {'username': 'trip'},
      'caption': null,
      'carousel_media': [
        {'image_versions2': {'candidates': [image(1080, 1350, 'https://cdn/p1.jpg')]}},
        {
          'image_versions2': {'candidates': [image(1080, 1920, 'https://cdn/v1.jpg')]},
          'video_versions': [image(1080, 1920, 'https://cdn/v1.mp4')],
        },
        {'image_versions2': {'candidates': [image(640, 800, 'https://cdn/p2s.jpg'), image(1440, 1800, 'https://cdn/p2.jpg')]}},
      ],
    };
    final info = InstagramExtractor.parseMedia(InstagramExtractor.findMedia(page(item), 'CAR1')!, 'u');
    expect(info.title, 'Instagram post by @trip');
    final photos = info.formats.where((f) => f.type == FormatType.image).toList();
    final videos = info.formats.where((f) => f.type == FormatType.video).toList();
    expect(photos.map((f) => f.downloadUrl), ['https://cdn/p1.jpg', 'https://cdn/p2.jpg']);
    expect(photos.map((f) => f.label), ['Photo 1', 'Photo 2']);
    expect(videos.single.downloadUrl, 'https://cdn/v1.mp4');
    expect(info.thumbnail, 'https://cdn/p1.jpg');
  });

  test('a page without the post gives null', () {
    expect(InstagramExtractor.findMedia('<html><script type="application/json">{}</script></html>', 'NOPE'), isNull);
  });
}
