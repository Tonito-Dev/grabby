import 'package:material_ui/material_ui.dart';
import 'package:iconsax_plus/iconsax_plus.dart';

import '../core/format.dart';

/// Broad category of a downloaded file, used for icons, colours and filters.
enum FileKind {
  // Categories follow Internet Download Manager's, plus Images.
  video('Video', 'Video', IconsaxPlusBroken.video_play, Color(0xFFE5484D)),
  audio('Music', 'Music', IconsaxPlusBroken.music, Color(0xFF8E4EC6)),
  image('Image', 'Images', IconsaxPlusBroken.gallery, Color(0xFF30A46C)),
  document('Document', 'Documents', IconsaxPlusBroken.document_text, Color(0xFF0090FF)),
  archive('Compressed', 'Compressed', IconsaxPlusBroken.archive, Color(0xFFE38A00)),
  app('Program', 'Programs', IconsaxPlusBroken.cpu, Color(0xFF12A594)),
  other('General', 'General', IconsaxPlusBroken.document, Color(0xFF7C8796));

  const FileKind(this.label, this.folder, this.icon, this.color);

  final String label;

  /// Sub-folder that finished files of this kind are sorted into.
  final String folder;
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
    'gz': archive, 'xz': archive, 'bz2': archive, 'iso': archive, 'img': archive,
    'apk': app, 'aab': app, 'exe': app, 'msi': app, 'dmg': app, 'pkg': app,
    'deb': app, 'rpm': app, 'appimage': app,
  };
}
