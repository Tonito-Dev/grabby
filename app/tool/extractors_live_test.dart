// Live check of the social extractors against real public posts.
// Needs a network connection:  flutter test tool/extractors_live_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:grabby/services/social_extractors.dart';

void main() {
  const urls = {
    'TikTok video': 'https://www.tiktok.com/@scout2015/video/6718335390845095173',
    'X video': 'https://x.com/freethenipple/status/643211948184596480',
  };
  for (final e in urls.entries) {
    test(e.key, () async {
      final info = await SocialExtractors.forSite(e.value);
      expect(info, isNotNull);
      // ignore: avoid_print
      print('${e.key}: "${info!.title}" by ${info.author}');
      for (final f in info.formats) {
        // ignore: avoid_print
        print('   ${f.type.name.padRight(6)} ${f.label} · ${f.detail} → ${f.downloadUrl!.substring(0, 60)}…');
      }
      expect(info.formats, isNotEmpty);
    }, timeout: const Timeout(Duration(minutes: 2)));
  }
}
