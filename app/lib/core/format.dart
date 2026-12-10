/// Human-friendly formatting helpers shared across the UI.
library;

String formatBytes(num bytes, {int decimals = 1}) {
  if (bytes <= 0) return '0 B';
  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  var value = bytes.toDouble();
  var unit = 0;
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024;
    unit++;
  }
  final digits = unit == 0 ? 0 : (value >= 100 ? 0 : decimals);
  return '${value.toStringAsFixed(digits)} ${units[unit]}';
}

String formatSpeed(double bytesPerSecond) =>
    bytesPerSecond <= 0 ? '—' : '${formatBytes(bytesPerSecond)}/s';

String formatEta(Duration? d) {
  if (d == null || d.isNegative || d.inSeconds == 0) return '';
  final h = d.inHours;
  final m = d.inMinutes.remainder(60);
  final s = d.inSeconds.remainder(60);
  if (h > 0) return '${h}h ${m}m left';
  if (m > 0) return '${m}m ${s.toString().padLeft(2, '0')}s left';
  return '${s}s left';
}

String formatDuration(Duration d) {
  final h = d.inHours;
  final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
  final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
  return h > 0 ? '$h:$m:$s' : '$m:$s';
}

String formatRelativeDate(DateTime date, {DateTime? now}) {
  now ??= DateTime.now();
  final diff = now.difference(date);
  if (diff.inMinutes < 1) return 'Just now';
  if (diff.inHours < 1) return '${diff.inMinutes} min ago';
  if (diff.inDays < 1) return '${diff.inHours} h ago';
  if (diff.inDays == 1) return 'Yesterday';
  if (diff.inDays < 7) return '${diff.inDays} days ago';
  const months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];
  final sameYear = date.year == now.year;
  return '${months[date.month - 1]} ${date.day}${sameYear ? '' : ', ${date.year}'}';
}

/// Extracts the first http(s) URL found in [text], or null.
String? extractUrl(String? text) {
  if (text == null) return null;
  final match = RegExp(r'https?://[^\s<>"]+', caseSensitive: false)
      .firstMatch(text.trim());
  return match?.group(0);
}

final _trailingDots = RegExp(r'[.\s]+$');

/// Makes [name] safe to use as a filename on every platform.
String sanitizeFilename(String name, {int maxLength = 150}) {
  var cleaned = name
      .replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1F]'), '_')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  if (cleaned.isEmpty) cleaned = 'download';
  if (cleaned.length > maxLength) {
    final dot = cleaned.lastIndexOf('.');
    final ext = dot > 0 && cleaned.length - dot <= 8 ? cleaned.substring(dot) : '';
    cleaned = cleaned.substring(0, maxLength - ext.length).replaceFirst(_trailingDots, '') + ext;
  }
  // Trailing dots and spaces are invalid on Windows and read badly ("your..jpg").
  cleaned = cleaned.replaceFirst(_trailingDots, '');
  return cleaned.isEmpty ? 'download' : cleaned;
}

/// Best-effort filename from a URL path, without query or fragment.
String filenameFromUrl(String url) {
  try {
    final uri = Uri.parse(url);
    final segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    if (segments.isNotEmpty) {
      final last = Uri.decodeComponent(segments.last);
      if (last.isNotEmpty) return sanitizeFilename(last);
    }
    if (uri.host.isNotEmpty) return sanitizeFilename(uri.host);
  } catch (_) {}
  return 'download-${DateTime.now().millisecondsSinceEpoch}';
}

String fileExtension(String filename) {
  final dot = filename.lastIndexOf('.');
  if (dot <= 0 || dot == filename.length - 1) return '';
  return filename.substring(dot + 1).toLowerCase();
}

/// MIME type for a filename, for handing files to other apps.
String mimeForFilename(String filename) {
  const types = {
    'mp4': 'video/mp4', 'm4v': 'video/mp4', 'mkv': 'video/x-matroska', 'webm': 'video/webm',
    'mov': 'video/quicktime', '3gp': 'video/3gpp', 'avi': 'video/x-msvideo',
    'mp3': 'audio/mpeg', 'm4a': 'audio/mp4', 'aac': 'audio/aac', 'flac': 'audio/flac',
    'wav': 'audio/wav', 'ogg': 'audio/ogg', 'opus': 'audio/opus',
    'jpg': 'image/jpeg', 'jpeg': 'image/jpeg', 'png': 'image/png', 'gif': 'image/gif',
    'webp': 'image/webp', 'heic': 'image/heic', 'bmp': 'image/bmp',
    'pdf': 'application/pdf', 'txt': 'text/plain', 'zip': 'application/zip',
    'apk': 'application/vnd.android.package-archive',
    'doc': 'application/msword',
    'docx': 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    'xlsx': 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    'pptx': 'application/vnd.openxmlformats-officedocument.presentationml.presentation',
  };
  return types[fileExtension(filename)] ?? '*/*';
}
