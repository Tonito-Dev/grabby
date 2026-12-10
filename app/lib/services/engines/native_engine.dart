import 'dart:convert';
import 'dart:io';

import 'package:background_downloader/background_downloader.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/platform.dart';
import '../../models/download_item.dart';
import '../media_resolver.dart' show kUserAgent;
import 'engine.dart';

/// Transfers driven by the background_downloader plugin.
///
/// * Android: WorkManager jobs promoted to a foreground service with a
///   progress notification, so downloads survive the app being backgrounded.
/// * iOS: background URLSession.
/// * Desktop: Dart isolates, so the UI isolate stays light.
class NativeEngine implements DownloadEngine {
  NativeEngine(this._listener);

  final EngineListener _listener;
  final FileDownloader _fd = FileDownloader();

  /// Where the native engine writes files before they are moved (mobile).
  static const _mobileSubdir = 'downloads';
  static const group = 'grabby';

  /// Directory for finished files on desktop, set from settings.
  String desktopDir = Platforms.defaultDesktopDownloadDir();

  /// Wait for Wi-Fi before starting (mobile data saver).
  bool wifiOnly = false;

  /// Put each file in a sub-folder named after its type.
  bool organize = true;

  /// Called when a mobile download finishes so the manager can move it to
  /// shared storage. Returns the final path.
  Future<String?> Function(Task task)? onMobileComplete;

  /// Called with the item id when the user taps a "Downloaded" notification.
  void Function(String id)? onNotificationTap;

  Future<void> init({required bool notifications}) async {
    // Listen before start() so updates from while the app was closed arrive.
    _fd.updates.listen(_onUpdate);
    // grabby queues whole files itself; the plugin's own limit only has to
    // leave room for every connection of every running file.
    await _fd.configure(globalConfig: [(Config.holdingQueue, (128, null, null))]);
    await _fd.configure(androidConfig: [
      (Config.runInForeground, Config.always),
    ]);
    configureNotifications(notifications);
    // Only the tap callback: status and progress keep arriving on [updates].
    _fd.registerCallbacks(
      group: group,
      taskNotificationTapCallback: (task, type) {
        if (type == NotificationType.complete) onNotificationTap?.call(task.taskId);
      },
    );
    await _fd.start(autoCleanDatabase: true);
  }

  void configureNotifications(bool enabled) {
    if (!Platforms.isMobile) return;
    if (!enabled) {
      // A running notification is still required for foreground mode on
      // Android, so keep a quiet one and drop the rest.
      _fd.configureNotificationForGroup(
        group,
        running: const TaskNotification('{displayName}', 'Downloading in background'),
        progressBar: true,
      );
      return;
    }
    _fd.configureNotificationForGroup(
      group,
      running: const TaskNotification(
          '{displayName}', '{progress} · {networkSpeed} · {timeRemaining} left'),
      complete: const TaskNotification('{displayName}', 'Downloaded · Tap to open'),
      error: const TaskNotification('{displayName}', 'Download failed · Open grabby to retry'),
      paused: const TaskNotification('{displayName}', 'Paused at {progress}'),
      progressBar: true,
    );
  }

  Future<bool> requestNotificationPermission() async {
    if (!Platforms.isMobile) return true;
    final perms = _fd.permissions;
    var status = await perms.status(PermissionType.notifications);
    if (status != PermissionStatus.granted) {
      status = await perms.request(PermissionType.notifications);
    }
    return status == PermissionStatus.granted;
  }

  @override
  Future<void> start(DownloadItem item) async {
    final task = await _buildTask(item);
    item.taskJson = jsonEncode(task.toJson());
    final ok = await _fd.enqueue(task);
    if (!ok) {
      _listener(item.id, const EngineEvent(
        status: DownloadStatus.failed,
        error: 'Could not start the download.',
      ));
    }
  }

  @override
  Future<void> pause(DownloadItem item) async {
    final task = await _taskFor(item);
    if (task is DownloadTask) {
      final paused = await _fd.pause(task);
      if (!paused) {
        // Server without resume support: stop it; it restarts from zero.
        await _fd.cancel(task);
        _listener(item.id, const EngineEvent(status: DownloadStatus.paused, received: 0));
      }
    }
  }

  @override
  Future<void> resume(DownloadItem item) async {
    final task = await _taskFor(item);
    if (task is DownloadTask && await _fd.resume(task)) return;
    // No resume data (for example after a cancel): start again.
    await start(item);
  }

  @override
  Future<void> cancel(DownloadItem item) async {
    await _fd.cancelTaskWithId(item.id);
  }

  Future<Task?> _taskFor(DownloadItem item) async {
    final record = await _fd.database.recordForId(item.id);
    if (record != null) return record.task;
    if (item.taskJson != null) return Task.createFromJsonString(item.taskJson!);
    return null;
  }

  Future<DownloadTask> _buildTask(DownloadItem item) async {
    final headers = {'User-Agent': kUserAgent, ...item.headers};
    final BaseDirectory base;
    final String directory;
    var filename = item.filename;
    if (Platforms.isDesktop) {
      base = BaseDirectory.root;
      directory = organize
          ? '$desktopDir${Platform.pathSeparator}${item.kind.folder}'
          : desktopDir;
      await Directory(directory).create(recursive: true);
      filename = _uniqueName(directory, filename);
    } else {
      base = BaseDirectory.applicationDocuments;
      directory = _mobileSubdir;
    }
    if (filename != item.filename) {
      _listener(item.id, EngineEvent(filename: filename));
    }

    const hints = {TransferHint.userInitiated, TransferHint.largeFile};
    if (item.chunks > 1) {
      return ParallelDownloadTask(
        taskId: item.id,
        url: item.url,
        filename: filename,
        headers: headers,
        chunks: item.chunks,
        baseDirectory: base,
        directory: directory,
        group: group,
        updates: Updates.statusAndProgress,
        requiresWiFi: wifiOnly,
        retries: 3,
        allowPause: true,
        displayName: item.title,
        transferHints: hints,
      );
    }
    return DownloadTask(
      taskId: item.id,
      url: item.url,
      filename: filename,
      headers: headers,
      baseDirectory: base,
      directory: directory,
      group: group,
      updates: Updates.statusAndProgress,
      requiresWiFi: wifiOnly,
      retries: 3,
      allowPause: true,
      displayName: item.title,
      transferHints: hints,
    );
  }

  static String _uniqueName(String dir, String filename) {
    final sep = Platform.pathSeparator;
    if (!File('$dir$sep$filename').existsSync()) return filename;
    final dot = filename.lastIndexOf('.');
    final stem = dot > 0 ? filename.substring(0, dot) : filename;
    final ext = dot > 0 ? filename.substring(dot) : '';
    for (var i = 1; i < 1000; i++) {
      final candidate = '$stem ($i)$ext';
      if (!File('$dir$sep$candidate').existsSync()) return candidate;
    }
    return '$stem-${DateTime.now().millisecondsSinceEpoch}$ext';
  }

  // Updates arrive for every task the plugin knows, including ones that
  // ran while the app was closed.
  Future<void> _onUpdate(TaskUpdate update) async {
    final id = update.task.taskId;
    switch (update) {
      case TaskProgressUpdate():
        final p = update.progress;
        if (p < 0) return; // negative values mirror status changes
        final size = update.hasExpectedFileSize ? update.expectedFileSize : null;
        _listener(id, EngineEvent(
          status: DownloadStatus.running,
          total: size,
          received: size == null ? null : (size * p).round(),
          speed: update.hasNetworkSpeed ? update.networkSpeed * 1000 * 1000 : 0,
          eta: update.hasTimeRemaining ? update.timeRemaining : null,
        ));
      case TaskStatusUpdate():
        switch (update.status) {
          case TaskStatus.enqueued:
          case TaskStatus.waitingToRetry:
            _listener(id, const EngineEvent(status: DownloadStatus.queued, speed: 0));
          case TaskStatus.running:
            _listener(id, const EngineEvent(status: DownloadStatus.running));
          case TaskStatus.paused:
            _listener(id, const EngineEvent(status: DownloadStatus.paused, speed: 0));
          case TaskStatus.canceled:
            _listener(id, const EngineEvent(status: DownloadStatus.canceled, speed: 0));
          case TaskStatus.notFound:
            _listener(id, const EngineEvent(
                status: DownloadStatus.failed, speed: 0,
                error: 'File not found on the server (404).'));
          case TaskStatus.failed:
            _listener(id, EngineEvent(
              status: DownloadStatus.failed,
              speed: 0,
              error: _describe(update.exception),
            ));
          case TaskStatus.complete:
            await _complete(update.task);
        }
    }
  }

  Future<void> _complete(Task task) async {
    final String path;
    try {
      path = Platforms.isDesktop
          ? await task.filePath()
          : await onMobileComplete?.call(task) ?? await task.filePath();
    } catch (e) {
      _listener(task.taskId, EngineEvent(
        status: DownloadStatus.failed,
        speed: 0,
        error: e.toString().replaceFirst('Exception: ', ''),
      ));
      return;
    }
    int? size;
    try {
      size = await File(path).length();
    } catch (_) {}
    _listener(task.taskId, EngineEvent(
      status: DownloadStatus.completed,
      filePath: path,
      total: size,
      received: size,
      speed: 0,
    ));
  }

  static String _describe(TaskException? e) {
    if (e == null) return 'Download failed.';
    return switch (e) {
      TaskConnectionException() => 'Connection lost. Check your network and retry.',
      TaskHttpException(:final httpResponseCode) =>
        'The server refused the download (HTTP $httpResponseCode).',
      TaskFileSystemException() => 'Could not write the file. Check free space.',
      _ => e.description,
    };
  }

  /// Folder where mobile downloads land before moving to shared storage.
  static Future<String> mobileWorkDir() async {
    final docs = await getApplicationDocumentsDirectory();
    return '${docs.path}${Platform.pathSeparator}$_mobileSubdir';
  }
}
