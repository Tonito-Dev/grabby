import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../models/download_item.dart';

/// Persists the download list as one small JSON file.
///
/// Writes are debounced and written atomically (temp file + rename), so a
/// burst of status changes costs a single disk write.
class DownloadStore {
  DownloadStore._(this._file);

  /// A store that never touches the disk (screenshots and tests).
  DownloadStore.memory() : _file = null;

  final File? _file;
  Timer? _debounce;
  List<DownloadItem> Function()? _snapshot;

  static Future<DownloadStore> open() async {
    final dir = await getApplicationSupportDirectory();
    await dir.create(recursive: true);
    return DownloadStore._(File('${dir.path}${Platform.pathSeparator}downloads.json'));
  }

  Future<List<DownloadItem>> load() async {
    final file = _file;
    if (file == null) return [];
    try {
      if (!await file.exists()) return [];
      final raw = jsonDecode(await file.readAsString());
      if (raw is! List) return [];
      return [
        for (final e in raw)
          if (e is Map<String, dynamic>) DownloadItem.fromJson(e),
      ];
    } catch (_) {
      return [];
    }
  }

  /// Schedules a save of whatever [snapshot] returns at write time.
  void scheduleSave(List<DownloadItem> Function() snapshot) {
    if (_file == null) return;
    _snapshot = snapshot;
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 800), flush);
  }

  Future<void> flush() async {
    _debounce?.cancel();
    _debounce = null;
    final snapshot = _snapshot;
    final file = _file;
    if (snapshot == null || file == null) return;
    final data = jsonEncode([for (final i in snapshot()) i.toJson()]);
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(data, flush: true);
    await tmp.rename(file.path);
  }
}
