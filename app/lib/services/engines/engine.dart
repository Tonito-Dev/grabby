import '../../models/download_item.dart';

/// A state change reported by an engine for one download.
class EngineEvent {
  const EngineEvent({
    this.status,
    this.received,
    this.total,
    this.speed,
    this.eta,
    this.error,
    this.filePath,
    this.filename,
    this.clearError = false,
  });

  final DownloadStatus? status;
  final int? received;
  final int? total;
  final double? speed;
  final Duration? eta;
  final String? error;
  final String? filePath;
  final String? filename;

  /// Clears a previous error message (for example on retry).
  final bool clearError;
}

typedef EngineListener = void Function(String id, EngineEvent event);

/// Common interface for the transfer engines.
abstract interface class DownloadEngine {
  Future<void> start(DownloadItem item);
  Future<void> pause(DownloadItem item);
  Future<void> resume(DownloadItem item);
  Future<void> cancel(DownloadItem item);
}
