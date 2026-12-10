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

  test('public embed: real reel link gives quality and length', () {
    const link = 'https://instagram.fmwz1-1.fna.fbcdn.net/o1/v/t2/f2/m367/AQM9WTTMjSsw3zwPAXnDD0Hi6SnyOE0SNveDm_CDDmV3Cbfg1hsQAM-sAv5upWV7REw-QFId5UKoRnQEE1lUp2ANL26cGL68JRjY7qE.mp4?_nc_cat=102&_nc_oc=AdpCxZhcwpnGefhvj0yoZUKsKjIiBIvp7yD4qgGgBSwZPYcUrY7ATkwXJHoIATqsRDE&_nc_sid=5e9851&_nc_ht=instagram.fmwz1-1.fna.fbcdn.net&_nc_ohc=EwI-lLnrwJIQ7kNvwE6Ti7y&efg=eyJ2ZW5jb2RlX3RhZyI6Inhwdl9wcm9ncmVzc2l2ZS5JTlNUQUdSQU0uQ0xJUFMuQzMuNzIwLmRhc2hfYmFzZWxpbmVfMV92MSIsInhwdl9hc3NldF9pZCI6MTY2NTM5MTQxNDMyNzc1NiwiYXNzZXRfYWdlX2RheXMiOjcyNCwidmlfdXNlY2FzZV9pZCI6MTAwOTksImR1cmF0aW9uX3MiOjU0LCJ1cmxnZW5fc291cmNlIjoid3d3In0%3D&ccb=17-1&vs=2850ebe4c090b0a6&_nc_vs=HBksFQIYQGlnX2VwaGVtZXJhbC9BNDQxQTFENDZFRTNEQkNEOUI2NUVDRjRCM0M5OEQ4RV92aWRlb19kYXNoaW5pdC5tcDQVAALIARIAFQIYRmlnX3hwdl9yZWVsc19wZXJtYW5lbnRfc3JfcHJvZC82MTYxMTkzMDA5ODY1MDdfNDU5OTE0Mzk2NjE5MzM5Mjc2Ni5tcDQVAgLIARIAKAAYABsDiAd1c2Vfb2lsATEScHJvZ3Jlc3NpdmVfcmVjaXBlATESY29weV9zYW1wbGVfZ3JvdXBzATEVAAAmmOfN-sSq9QUVAigCQzMsF0BLAAAAAAAAGBJkYXNoX2Jhc2VsaW5lXzFfdjERAHX-B2XmnQEA&_nc_gid=g1gk4GvhalEJGazsqQQPYw&_nc_map=urlgen_bucketless&_nc_zt=28&_nc_enc=U3mZTWwHyd5hv2_hGn_23QMShIhr-6SLBy33a73nKtSD4bauPKwruHGkMbz65sALJy8rp2AumZ8R-jEGVv85BL7dgsto1ynCnpKS_u98hogbZNeEbz-IniiagRs&oh=00_AQUU-6BE3g_L68LMAdWluXvJJa46FAIBINDoTKt4TmAB5w&oe=6B20124F';
    final info = InstagramEmbed(
      media: const [EmbedMedia(true, link, 'https://cdn/poster.jpg')],
      user: 'sunshinenateastro',
      caption: 'Jupiter & Moon Friday the 13th\n#jupiter #moon',
    ).toMediaInfo('https://www.instagram.com/reel/DDmBy_zRria/', 'DDmBy_zRria');
    expect(info.title, 'Jupiter & Moon Friday the 13th');
    expect(info.author, '@sunshinenateastro · Instagram');
    expect(info.thumbnail, 'https://cdn/poster.jpg');
    expect(info.duration, const Duration(seconds: 54));
    final video = info.formats.single;
    expect(video.type, FormatType.video);
    expect(video.label, '720p');
    expect(video.filename, endsWith('.mp4'));
  });

  test('public embed: photos only', () {
    final info = InstagramEmbed(media: const [EmbedMedia(false, 'https://cdn/a.jpg'), EmbedMedia(false, 'https://cdn/b.jpg')], user: 'natgeo')
        .toMediaInfo('u', 'Bbz8n3SDIeR');
    expect(info.formats.map((f) => f.label), ['Photo 1', 'Photo 2']);
    expect(info.formats.every((f) => f.type == FormatType.image), isTrue);
    expect(info.thumbnail, 'https://cdn/a.jpg');
  });
}
