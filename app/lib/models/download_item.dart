import 'package:flutter/foundation.dart';

import 'file_kind.dart';

enum DownloadStatus {
  queued,
  running,
  paused,
  completed,
  failed,
  canceled;

  bool get isActive => this == queued || this == running || this == paused;
  bool get isFinished => this == completed || this == failed || this == canceled;
}

/// Which engine performs the transfer.
///
/// * [native]: the background_downloader plugin. It runs in a WorkManager
///   job on Android, URLSession on iOS and an isolate on desktop, so
///   transfers keep going while the app is in the background.
/// * [ytdlp]: an external `yt-dlp` process (desktop only) for video sites
///   that need stream merging.
enum EngineKind { native, ytdlp }

/// A single download. Each item is its own [ChangeNotifier] so a progress
/// tick only rebuilds the one row that shows it, not the whole list.
class DownloadItem extends ChangeNotifier {
  DownloadItem({
    required this.id,
    required this.url,
    required this.sourceUrl,
    required this.title,
    required this.filename,
    required this.engine,
    required this.createdAt,
    this.thumbnail,
    this.formatId,
    this.qualityLabel,
    this.headers = const {},
    this.status = DownloadStatus.queued,
    this.received = 0,
    this.total = 0,
    this.speed = 0,
    this.eta,
    this.error,
    this.filePath,
    this.completedAt,
    this.taskJson,
    this.chunks = 1,
    this.audioUrl,
  });

  final String id;

  /// The URL that is actually fetched (a direct file or stream URL).
  final String url;

  /// The URL the user pasted or shared (a page URL for video sites).
  final String sourceUrl;

  final EngineKind engine;
  final DateTime createdAt;
  final Map<String, String> headers;

  /// A separate audio track to merge into [url] once it finishes (YouTube
  /// keeps HD picture and sound in different files).
  final String? audioUrl;

  String title;
  String filename;
  String? thumbnail;
  String? formatId;
  String? qualityLabel;
  DownloadStatus status;
  int received;
  int total;
  double speed; // bytes per second
  Duration? eta;
  String? error;
  String? filePath;
  DateTime? completedAt;
  String? taskJson;
  int chunks;

  FileKind get kind => FileKind.fromFilename(filename);

  double get progress {
    if (status == DownloadStatus.completed) return 1;
    if (total <= 0) return 0;
    return (received / total).clamp(0.0, 1.0);
  }

  bool get hasKnownSize => total > 0;

  /// Applies changes and notifies listeners only if something differs.
  void apply({
    DownloadStatus? status,
    int? received,
    int? total,
    double? speed,
    Duration? eta,
    bool clearEta = false,
    String? error,
    bool clearError = false,
    String? filePath,
    String? filename,
    String? title,
    DateTime? completedAt,
    String? taskJson,
  }) {
    var changed = false;
    if (status != null && status != this.status) {
      this.status = status;
      changed = true;
    }
    if (received != null && received != this.received) {
      this.received = received;
      changed = true;
    }
    if (total != null && total > 0 && total != this.total) {
      this.total = total;
      changed = true;
    }
    if (speed != null && speed != this.speed) {
      this.speed = speed;
      changed = true;
    }
    if (clearEta && this.eta != null) {
      this.eta = null;
      changed = true;
    } else if (eta != null && eta != this.eta) {
      this.eta = eta;
      changed = true;
    }
    if (clearError && this.error != null) {
      this.error = null;
      changed = true;
    } else if (error != null && error != this.error) {
      this.error = error;
      changed = true;
    }
    if (filePath != null && filePath != this.filePath) {
      this.filePath = filePath;
      changed = true;
    }
    if (filename != null && filename != this.filename) {
      this.filename = filename;
      changed = true;
    }
    if (title != null && title != this.title) {
      this.title = title;
      changed = true;
    }
    if (completedAt != null) {
      this.completedAt = completedAt;
      changed = true;
    }
    if (taskJson != null) this.taskJson = taskJson;
    if (changed) notifyListeners();
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'url': url,
        'sourceUrl': sourceUrl,
        'title': title,
        'filename': filename,
        'engine': engine.name,
        'createdAt': createdAt.millisecondsSinceEpoch,
        if (thumbnail != null) 'thumbnail': thumbnail,
        if (formatId != null) 'formatId': formatId,
        if (qualityLabel != null) 'qualityLabel': qualityLabel,
        if (headers.isNotEmpty) 'headers': headers,
        'status': status.name,
        'received': received,
        'total': total,
        if (error != null) 'error': error,
        if (filePath != null) 'filePath': filePath,
        if (completedAt != null)
          'completedAt': completedAt!.millisecondsSinceEpoch,
        if (taskJson != null) 'taskJson': taskJson,
        'chunks': chunks,
        if (audioUrl != null) 'audioUrl': audioUrl,
      };

  factory DownloadItem.fromJson(Map<String, dynamic> json) {
    T byName<T extends Enum>(List<T> values, Object? name, T fallback) =>
        values.firstWhere((v) => v.name == name, orElse: () => fallback);
    return DownloadItem(
      id: json['id'] as String,
      url: json['url'] as String,
      sourceUrl: (json['sourceUrl'] ?? json['url']) as String,
      title: (json['title'] ?? json['filename'] ?? '') as String,
      filename: (json['filename'] ?? 'download') as String,
      engine: byName(EngineKind.values, json['engine'], EngineKind.native),
      createdAt: DateTime.fromMillisecondsSinceEpoch(
          (json['createdAt'] as num?)?.toInt() ?? 0),
      thumbnail: json['thumbnail'] as String?,
      formatId: json['formatId'] as String?,
      qualityLabel: json['qualityLabel'] as String?,
      headers: (json['headers'] as Map?)?.cast<String, String>() ?? const {},
      status: byName(DownloadStatus.values, json['status'], DownloadStatus.failed),
      received: (json['received'] as num?)?.toInt() ?? 0,
      total: (json['total'] as num?)?.toInt() ?? 0,
      error: json['error'] as String?,
      filePath: json['filePath'] as String?,
      completedAt: json['completedAt'] == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(
              (json['completedAt'] as num).toInt()),
      taskJson: json['taskJson'] as String?,
      chunks: (json['chunks'] as num?)?.toInt() ?? 1,
      audioUrl: json['audioUrl'] as String?,
    );
  }
}
