import 'package:material_ui/material_ui.dart';
import 'package:iconsax_plus/iconsax_plus.dart';

import '../core/format.dart';

/// Broad category of a downloaded file, used for icons, colours and filters.
enum FileKind {
  video('Video', IconsaxPlusBroken.video_play, Color(0xFFFF6B6B)),
  audio('Audio', IconsaxPlusBroken.music, Color(0xFFB57BFF)),
  image('Image', IconsaxPlusBroken.gallery, Color(0xFF3DD5A0)),
  document('Document', IconsaxPlusBroken.document_text, Color(0xFF4D9DFF)),
  archive('Archive', IconsaxPlusBroken.archive, Color(0xFFFFB547)),
  app('App', IconsaxPlusBroken.mobile_programming, Color(0xFF26C6DA)),
  other('File', IconsaxPlusBroken.document, Color(0xFF8E9BB0));

  const FileKind(this.label, this.icon, this.color);

  final String label;
  final IconData icon;
  final Color color;

  static FileKind fromFilename(String filename) {
    final ext = fileExtension(filename);
    return _byExtension[ext] ?? FileKind.other;
  }

  static const _byExtension = <String, FileKind>{
    'mp4': video, 'mkv': video, 'webm': video, 'mov': video, 'avi': video,
    'm4v': video, 'flv': video, 'wmv': video, '3gp': video, 'ts': video,
    'mp3': audio, 'm4a': audio, 'aac': audio, 'flac': audio, 'wav': audio,
    'ogg': audio, 'opus': audio, 'wma': audio,
    'jpg': image, 'jpeg': image, 'png': image, 'gif': image, 'webp': image,
    'svg': image, 'bmp': image, 'heic': image, 'avif': image,
    'pdf': document, 'doc': document, 'docx': document, 'xls': document,
    'xlsx': document, 'ppt': document, 'pptx': document, 'txt': document,
    'csv': document, 'epub': document, 'md': document, 'rtf': document,
    'zip': archive, 'rar': archive, '7z': archive, 'tar': archive,
    'gz': archive, 'xz': archive, 'bz2': archive, 'iso': archive,
    'apk': app, 'aab': app, 'exe': app, 'msi': app, 'dmg': app, 'pkg': app,
    'deb': app, 'rpm': app, 'appimage': app,
  };
}
