import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:background_downloader/background_downloader.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../core/format.dart';
import '../core/platform.dart';
import '../models/download_item.dart';
import '../models/file_kind.dart';
import '../models/media_info.dart';
import 'download_store.dart';
import 'engines/engine.dart';
import 'engines/native_engine.dart';
import 'engines/ytdlp_engine.dart';
import 'media_resolver.dart';
import 'settings_controller.dart';

/// Totals for the header: refreshed once a second, only while downloading.
@immutable
class TransferStats {
  const TransferStats({this.active = 0, this.paused = 0, this.speed = 0, this.received = 0, this.total = 0});
  final int active;

  /// How many of [active] are paused.
  final int paused;

  bool get allPaused => active > 0 && paused == active;
  final double speed;
  final int received;
  final int total;

  double get progress => total > 0 ? (received / total).clamp(0, 1) : 0;

  @override
  bool operator ==(Object other) =>
      other is TransferStats &&
      other.active == active &&
      other.paused == paused &&
      other.speed == speed &&
      other.received == received &&
      other.total == total;

  @override
  int get hashCode => Object.hash(active, paused, speed, received, total);
}

/// Owns the list of downloads and routes commands to the right engine.
///
/// Listeners of this object are told only about list changes (added,
/// removed, status changed). Progress goes to each [DownloadItem], so a busy
/// download repaints one row instead of the whole screen.
class DownloadManager extends ChangeNotifier {
  DownloadManager._(this.settings, this._store) {
    _native = NativeEngine(_onEngineEvent)
      ..onMobileComplete = _moveToSharedStorage
      ..onNotificationTap = (id) {
        final item = _byId[id];
        if (item != null) _taps.add(item);
      };
    _ytdlp = YtdlpEngine(_onEngineEvent);
  }

  final SettingsController settings;

  // Single-subscription, so a tap that launched the app waits for the UI.
  final _taps = StreamController<DownloadItem>();

  /// Finished downloads whose notification the user tapped.
  Stream<DownloadItem> get notificationTaps => _taps.stream;
  final DownloadStore _store;
  final MediaResolver resolver = MediaResolver();
  late final NativeEngine _native;
  late final YtdlpEngine _ytdlp;

  final List<DownloadItem> _items = [];
  final Map<String, DownloadItem> _byId = {};
  final ValueNotifier<TransferStats> stats = ValueNotifier(const TransferStats());
  final StreamController<DownloadItem> _finished = StreamController.broadcast();
  Timer? _statsTimer;
  int _idCounter = 0;

  // Queue, as in IDM: grabby decides when each download starts, so the
  // "simultaneous downloads" limit counts files, not connections.
  final Set<String> _dispatched = {};
  final Set<String> _resumeIds = {};

  /// Emits each download once when it completes, fails or is canceled.
  Stream<DownloadItem> get finished => _finished.stream;

  List<DownloadItem> get items => List.unmodifiable(_items);
  Iterable<DownloadItem> get active => _items.where((i) => i.status.isActive);
  Iterable<DownloadItem> get completed =>
      _items.where((i) => i.status == DownloadStatus.completed);
  Iterable<DownloadItem> get failed => _items.where(
      (i) => i.status == DownloadStatus.failed || i.status == DownloadStatus.canceled);
  DownloadItem? byId(String id) => _byId[id];

  /// A manager showing [items] without starting any engine (screenshots).
  @visibleForTesting
  factory DownloadManager.preview(SettingsController settings, List<DownloadItem> items) {
    final m = DownloadManager._(settings, DownloadStore.memory());
    for (final i in items) {
      m._items.add(i);
      m._byId[i.id] = i;
    }
    m._refreshStats();
    return m;
  }

  static Future<DownloadManager> create(SettingsController settings) async {
    final store = await DownloadStore.open();
    final manager = DownloadManager._(settings, store);
    await manager._init();
    return manager;
  }

  Future<void> _init() async {
    final saved = await _store.load();
    saved.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    for (final item in saved) {
      // yt-dlp processes do not survive a restart: show them as paused.
      if (item.engine == EngineKind.ytdlp && item.status.isActive) {
        item.status = DownloadStatus.paused;
      }
      item.speed = 0;
      _items.add(item);
      _byId[item.id] = item;
    }

    _applyDirs();
    settings.addListener(_onSettingsChanged);
    await _native.init(notifications: settings.notifications);

    // Native transfers that were already handed to the engine keep running
    // in the background; anything else still waiting goes through the queue.
    for (final item in _items) {
      if (item.engine != EngineKind.native || item.status == DownloadStatus.paused) continue;
      if (!item.status.isActive) continue;
      final record = await FileDownloader().database.recordForId(item.id);
      if (record != null && !record.status.isFinalState) _dispatched.add(item.id);
    }
    _lastConcurrency = settings.maxConcurrent;
    _pump();
  }

  int _lastConcurrency = -1;
  bool _lastNotifications = true;

  void _applyDirs() {
    _native
      ..desktopDir = settings.downloadDir
      ..wifiOnly = settings.wifiOnly
      ..organize = settings.organizeFolders;
  _ytdlp
      ..outputDir = settings.downloadDir
      ..organize = settings.organizeFolders;
  }

  void _onSettingsChanged() {
    _applyDirs();
    if (settings.maxConcurrent != _lastConcurrency) {
      _lastConcurrency = settings.maxConcurrent;
      _pump();
    }
    if (settings.notifications != _lastNotifications) {
      _lastNotifications = settings.notifications;
      _native.configureNotifications(settings.notifications);
    }
  }

  Future<bool> requestNotificationPermission() => _native.requestNotificationPermission();

  // ── Adding ────────────────────────────────────────────────────────────

  String _newId() =>
      '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}${(_idCounter++).toRadixString(36)}';

  /// Starts downloading [format] of [info].
  Future<DownloadItem> add(
    MediaInfo info,
    MediaFormat format, {
    Map<String, String> headers = const {},
  }) async {
    // Ask again if notifications are on but permission was never given.
    if (Platforms.isMobile && settings.notifications) unawaited(requestNotificationPermission());
    final useYtdlp = format.ytdlpFormat != null;
    // YouTube throttles whole-file requests to about playback speed but
    // serves byte ranges at full speed, so its files always go in parts.
    final youtube = (format.downloadUrl ?? '').contains('googlevideo.com');
    final ranges = format.acceptsRanges && (youtube || (format.size ?? 0) >= 4 * 1024 * 1024);
    final item = DownloadItem(
      id: _newId(),
      url: format.downloadUrl ?? info.sourceUrl,
      sourceUrl: info.sourceUrl,
      title: info.isVideoSite ? info.title : format.filename,
      filename: sanitizeFilename(format.filename),
      engine: useYtdlp ? EngineKind.ytdlp : EngineKind.native,
      createdAt: DateTime.now(),
      thumbnail: info.thumbnail,
      formatId: format.ytdlpFormat,
      // Video sites show the chosen quality; plain files show their type.
      qualityLabel: info.isVideoSite ? (format.detail ?? format.label) : null,
      headers: {...format.headers, ...headers},
      total: format.size ?? 0,
      chunks: !useYtdlp && ranges ? (youtube ? math.max(settings.connections, 4) : settings.connections) : 1,
      audioUrl: useYtdlp ? null : format.audioUrl,
    );
    _items.insert(0, item);
    _byId[item.id] = item;
    notifyListeners();
    _save();
    _pump();
    return item;
  }

  /// Adds a direct link without asking for a format (browser extension,
  /// quick add). Video-site links use the recommended format.
  Future<DownloadItem> addUrl(
    String url, {
    String? filename,
    Map<String, String> headers = const {},
  }) async {
    final info = await resolver.resolve(url, headers: headers);
    var format = info.formats.firstWhere((f) => f.recommended, orElse: () => info.formats.first);
    if (filename != null && filename.isNotEmpty && !info.isVideoSite) {
      format = MediaFormat(
        id: format.id,
        type: format.type,
        label: format.label,
        detail: format.detail,
        extension: fileExtension(filename),
        filename: sanitizeFilename(filename),
        downloadUrl: format.downloadUrl,
        size: format.size,
        acceptsRanges: format.acceptsRanges,
        recommended: true,
      );
    }
    return add(info, format, headers: headers);
  }

  /// True if [url] is already downloading.
  bool isDownloading(String url) =>
      _items.any((i) => i.status.isActive && (i.sourceUrl == url || i.url == url));

  // ── Commands ──────────────────────────────────────────────────────────

  DownloadEngine _engineFor(DownloadItem item) =>
      item.engine == EngineKind.ytdlp ? _ytdlp : _native;

  Future<void> pause(DownloadItem item) async {
    if (!item.status.isActive || item.status == DownloadStatus.paused) return;
    if (!_dispatched.contains(item.id)) {
      // Still waiting in grabby's queue: nothing to stop in the engine.
      _setLocal(item, DownloadStatus.paused);
      return;
    }
    await _engineFor(item).pause(item);
  }

  Future<void> resume(DownloadItem item) async {
    if (item.status != DownloadStatus.paused) return;
    item.apply(status: DownloadStatus.queued, clearError: true);
    notifyListeners();
    _resumeIds.add(item.id);
    _pump();
  }

  Future<void> cancel(DownloadItem item) async {
    if (!item.status.isActive) return;
    if (!_dispatched.contains(item.id)) {
      _setLocal(item, DownloadStatus.canceled);
      _finished.add(item);
      return;
    }
    await _engineFor(item).cancel(item);
  }

  /// Starts a failed or canceled download again from the beginning.
  Future<void> retry(DownloadItem item) async {
    item.apply(status: DownloadStatus.queued, received: 0, speed: 0, clearError: true);
    _resumeIds.remove(item.id);
    notifyListeners();
    _save();
    _pump();
  }

  void _setLocal(DownloadItem item, DownloadStatus status) {
    item.apply(status: status, speed: 0, clearEta: true);
    notifyListeners();
    _save();
    _refreshStats();
  }

  /// Starts waiting downloads, oldest first, up to the concurrency limit.
  void _pump() {
    final waiting = _items.reversed
        .where((i) => i.status == DownloadStatus.queued && !_dispatched.contains(i.id))
        .toList();
    for (final item in waiting) {
      if (_dispatched.length >= settings.maxConcurrent) break;
      _dispatched.add(item.id);
      final engine = _engineFor(item);
      unawaited(_resumeIds.remove(item.id) ? engine.resume(item) : engine.start(item));
    }
    _ensureStatsTimer();
  }

  Future<void> pauseAll() async {
    for (final i in active.toList()) {
      await pause(i);
    }
  }

  Future<void> resumeAll() async {
    for (final i in _items.where((i) => i.status == DownloadStatus.paused).toList()) {
      await resume(i);
    }
  }

  /// Removes [item] from the list, and optionally deletes the file.
  Future<void> remove(DownloadItem item, {bool deleteFile = false}) async {
    if (_dispatched.remove(item.id)) await _engineFor(item).cancel(item);
    _resumeIds.remove(item.id);
    _items.remove(item);
    _byId.remove(item.id);
    notifyListeners();
    _save();
    if (deleteFile && item.filePath != null) {
      try {
        await File(item.filePath!).delete();
      } catch (_) {}
    }
    unawaited(FileDownloader().database.deleteRecordWithId(item.id));
    item.dispose();
  }

  Future<void> clearFinished() async {
    final done = _items.where((i) => i.status.isFinished).toList();
    for (final i in done) {
      _items.remove(i);
      _byId.remove(i.id);
      i.dispose();
    }
    notifyListeners();
    _save();
  }

  Future<bool> fileExists(DownloadItem item) async =>
      item.filePath != null && await File(item.filePath!).exists();

  static const _files = MethodChannel('grabby/files');

  /// Opens the file in another app (Android shows an "Open with" chooser).
  Future<void> openFile(DownloadItem item) async {
    final path = item.filePath;
    if (path == null) return;
    if (Platforms.isAndroid && await _android('open', path)) return;
    if (Platforms.isMobile) {
      await FileDownloader().openFile(filePath: path);
    } else {
      await _desktopOpen(path);
    }
  }

  /// Opens Android's notification settings for grabby (sound, pop-up).
  Future<bool> openNotificationSettings() async {
    if (!Platforms.isAndroid) return false;
    try {
      return await _files.invokeMethod<bool>('notificationSettings') ?? false;
    } on PlatformException {
      return false;
    }
  }

  /// Whether [share] works on this platform.
  bool get canShare => Platforms.isAndroid;

  /// Shares the file itself (not the link) through the system share sheet.
  Future<bool> share(DownloadItem item) async {
    final path = item.filePath;
    return path != null && Platforms.isAndroid && await _android('share', path);
  }

  Future<bool> _android(String method, String path) async {
    try {
      return await _files.invokeMethod<bool>(method, {'path': path, 'mime': mimeForFilename(path)}) ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  /// Reveals the file in the system file manager (desktop).
  Future<void> showInFolder(DownloadItem item) async {
    final path = item.filePath;
    if (Platform.isMacOS && path != null) {
      await Process.run('open', ['-R', path]);
    } else if (Platform.isWindows && path != null) {
      await Process.run('explorer', ['/select,', path]);
    } else {
      await _desktopOpen(path == null ? settings.downloadDir : File(path).parent.path);
    }
  }

  /// Folder an item is (or will be) saved in, for display.
  String folderLabel(DownloadItem item) {
    final organized = settings.organizeFolders;
    if (Platforms.isAndroid) {
      return organized ? 'Download › Grabby › ${item.kind.folder}' : 'Download › Grabby';
    }
    if (Platforms.isIOS) return organized ? 'Grabby › ${item.kind.folder}' : 'Grabby';
    final path = item.filePath;
    if (path != null) {
      final parts = File(path).parent.path.split(Platform.pathSeparator).where((p) => p.isNotEmpty).toList();
      return parts.length <= 2 ? parts.join(' › ') : parts.sublist(parts.length - 2).join(' › ');
    }
    final base = settings.downloadDir.split(Platform.pathSeparator).where((p) => p.isNotEmpty).last;
    return organized ? '$base › ${item.kind.folder}' : base;
  }

  Future<void> openDownloadsFolder([FileKind? kind]) async {
    final dir = kind != null && settings.organizeFolders
        ? '${settings.downloadDir}${Platform.pathSeparator}${kind.folder}'
        : settings.downloadDir;
    await Directory(dir).create(recursive: true);
    await _desktopOpen(dir);
  }

  static Future<void> _desktopOpen(String target) async {
    if (Platform.isMacOS) {
      await Process.run('open', [target]);
    } else if (Platform.isWindows) {
      await Process.run('explorer', [target]);
    } else {
      await Process.run('xdg-open', [target]);
    }
  }

  // ── Engine events ─────────────────────────────────────────────────────

  void _onEngineEvent(String id, EngineEvent e) {
    final item = _byId[id];
    if (item == null) return; // a task the user already removed
    final before = item.status;
    final finishing = e.status != null && e.status!.isFinished && !before.isFinished;
    item.apply(
      status: e.status,
      received: e.received,
      total: e.total,
      speed: e.speed,
      eta: e.eta,
      clearEta: e.status != null && e.status != DownloadStatus.running,
      error: e.error,
      clearError: e.clearError,
      filePath: e.filePath,
      filename: e.filename,
      completedAt: finishing ? DateTime.now() : null,
    );
    if (item.status != before || e.filename != null || e.filePath != null) {
      notifyListeners();
      _save();
    }
    if (finishing) _finished.add(item);
    if (item.status == DownloadStatus.paused || item.status.isFinished) {
      // A slot freed up: start the next waiting download.
      if (_dispatched.remove(id)) _pump();
    }
    if (item.status == DownloadStatus.running) _ensureStatsTimer();
  }

  /// Fetches [item]'s separate audio track and merges it into the finished
  /// video file in place (no re-encoding; Android's MediaMuxer).
  Future<void> _mergeAudioTrack(DownloadItem item, Task task) async {
    final video = await task.filePath();
    final dir = File(video).parent.path;
    final audio = File('$dir/${item.id}.audio');
    final merged = File('$dir/${item.id}.merged.${fileExtension(item.filename)}');
    item.apply(status: DownloadStatus.running, speed: 0, clearEta: true);
    final client = HttpClient();
    try {
      // In 2 MB ranges: YouTube throttles one long request.
      final sink = audio.openWrite();
      try {
        var from = 0;
        while (true) {
          final req = await client.getUrl(Uri.parse(item.audioUrl!))
            ..headers.set('Range', 'bytes=$from-${from + 2 * 1024 * 1024 - 1}');
          final res = await req.close();
          if (res.statusCode >= 400) throw Exception('The sound track was refused (HTTP ${res.statusCode}).');
          var got = 0;
          await for (final b in res) {
            got += b.length;
            sink.add(b);
          }
          final total = int.tryParse(res.headers.value('content-range')?.split('/').last ?? '');
          from += got;
          if (got == 0 || res.statusCode == 200 || total == null || from >= total) break;
        }
      } finally {
        await sink.close();
      }
      final ok = await _files.invokeMethod<bool>('mergeAv', {
        'video': video,
        'audio': audio.path,
        'out': merged.path,
      });
      if (ok != true) throw Exception('Could not add the sound to this video.');
      await merged.rename(video);
    } finally {
      client.close(force: true);
      for (final f in [audio, merged]) {
        if (f.existsSync()) f.deleteSync();
      }
    }
  }

  Future<String?> _moveToSharedStorage(Task task) async {
    final item = _byId[task.taskId];
    if (item?.audioUrl != null) await _mergeAudioTrack(item!, task);
    if (!Platforms.isAndroid) return task.filePath();
    try {
      final folder = settings.organizeFolders
          ? 'Grabby/${FileKind.fromFilename(task.filename).folder}'
          : 'Grabby';
      return await FileDownloader()
              .moveToSharedStorage(task as DownloadTask, SharedStorage.downloads, directory: folder) ??
          await task.filePath();
    } catch (_) {
      return task.filePath();
    }
  }

  // ── Stats ─────────────────────────────────────────────────────────────

  /// Runs a one-second ticker only while something is active, so an idle
  /// app in the tray does no periodic work at all.
  void _ensureStatsTimer() {
    _refreshStats();
    if (_statsTimer != null) return;
    if (!active.any((i) => i.status != DownloadStatus.paused)) return;
    _statsTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      _refreshStats();
      if (!active.any((i) => i.status != DownloadStatus.paused)) {
        _statsTimer?.cancel();
        _statsTimer = null;
        _refreshStats();
      }
    });
  }

  void _refreshStats() {
    var count = 0;
    var paused = 0;
    var speed = 0.0;
    var received = 0;
    var total = 0;
    for (final i in _items) {
      if (!i.status.isActive) continue;
      count++;
      if (i.status == DownloadStatus.paused) paused++;
      if (i.status == DownloadStatus.running) speed += i.speed;
      received += i.received;
      total += i.total;
    }
    stats.value = TransferStats(active: count, paused: paused, speed: speed, received: received, total: total);
  }

  void _save() => _store.scheduleSave(() => _items);

  /// Flushes state and stops yt-dlp processes. Native tasks keep running.
  Future<void> shutdown() async {
    await _store.flush();
    await _ytdlp.dispose();
  }

  @override
  void dispose() {
    settings.removeListener(_onSettingsChanged);
    _statsTimer?.cancel();
    _finished.close();
    stats.dispose();
    super.dispose();
  }
}
