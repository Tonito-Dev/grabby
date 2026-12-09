import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../../models/download_item.dart';
import 'engine.dart';

/// Desktop engine that runs `yt-dlp` for video sites.
///
/// Pause stops the process; yt-dlp keeps its `.part` file, so resuming picks
/// up where it left off. A small internal queue honours the concurrency limit.
class YtdlpEngine implements DownloadEngine {
  YtdlpEngine(this._listener);

  final EngineListener _listener;
  final Map<String, Process> _running = {};
  final Set<String> _stopping = {};
  final List<DownloadItem> _waiting = [];

  String outputDir = '';
  /// The manager queues downloads; this is only a safety net.
  int maxConcurrent = 16;
  bool organize = true;

  String _dirFor(DownloadItem item) =>
      organize ? '$outputDir${Platform.pathSeparator}${item.kind.folder}' : outputDir;

  static const _marker = 'GRABBY';

  @override
  Future<void> start(DownloadItem item) async {
    if (_running.containsKey(item.id) || _waiting.contains(item)) return;
    if (_running.length >= maxConcurrent) {
      _waiting.add(item);
      _listener(item.id, const EngineEvent(status: DownloadStatus.queued));
      return;
    }
    await _spawn(item);
  }

  @override
  Future<void> pause(DownloadItem item) async {
    if (_waiting.remove(item)) {
      _listener(item.id, const EngineEvent(status: DownloadStatus.paused, speed: 0));
      return;
    }
    await _stop(item.id);
    _listener(item.id, const EngineEvent(status: DownloadStatus.paused, speed: 0));
  }

  @override
  Future<void> resume(DownloadItem item) => start(item);

  @override
  Future<void> cancel(DownloadItem item) async {
    _waiting.remove(item);
    await _stop(item.id);
    await _deletePartials(item);
    _listener(item.id, const EngineEvent(status: DownloadStatus.canceled, speed: 0));
  }

  Future<void> _stop(String id) async {
    final p = _running[id];
    if (p == null) return;
    _stopping.add(id);
    p.kill();
    await p.exitCode.timeout(const Duration(seconds: 5), onTimeout: () {
      p.kill(ProcessSignal.sigkill);
      return -1;
    });
  }

  String _stem(DownloadItem item) {
    final dot = item.filename.lastIndexOf('.');
    return dot > 0 ? item.filename.substring(0, dot) : item.filename;
  }

  Future<void> _spawn(DownloadItem item) async {
    final dir = _dirFor(item);
    await Directory(dir).create(recursive: true);
    final sep = Platform.pathSeparator;
    final args = <String>[
      '--newline',
      '--no-playlist',
      '--no-simulate',
      '--progress',
      '--continue',
      '--concurrent-fragments', '8',
      '--progress-template',
      'download:$_marker %(progress.downloaded_bytes)s %(progress.total_bytes)s '
          '%(progress.total_bytes_estimate)s %(progress.speed)s %(progress.eta)s',
      '--print', 'after_move:${_marker}FILE %(filepath)s',
      '-f', item.formatId ?? 'bv*+ba/b',
      if ((item.formatId ?? '').contains('+')) ...['--merge-output-format', 'mp4'],
      '-o', '$dir$sep${_stem(item)}.%(ext)s',
      item.sourceUrl,
    ];

    final Process process;
    try {
      process = await Process.start('yt-dlp', args);
    } catch (e) {
      _listener(item.id, const EngineEvent(
        status: DownloadStatus.failed,
        error: 'yt-dlp is not installed. Install it to download from video sites.',
      ));
      return;
    }
    _running[item.id] = process;
    _listener(item.id, const EngineEvent(status: DownloadStatus.running, clearError: true));

    String? finalPath;
    final errors = <String>[];
    var lastEmit = DateTime.fromMillisecondsSinceEpoch(0);

    void onLine(String line) {
      if (line.startsWith('${_marker}FILE ')) {
        finalPath = line.substring(_marker.length + 5).trim();
        return;
      }
      if (line.startsWith('$_marker ')) {
        final now = DateTime.now();
        // Throttle UI updates to four a second.
        if (now.difference(lastEmit).inMilliseconds < 250) return;
        lastEmit = now;
        final parts = line.split(' ');
        num? n(int i) => i < parts.length ? num.tryParse(parts[i]) : null;
        final received = n(1)?.toInt();
        final total = (n(2) ?? n(3))?.toInt();
        final speed = n(4)?.toDouble();
        final eta = n(5)?.toInt();
        _listener(item.id, EngineEvent(
          status: DownloadStatus.running,
          received: received,
          total: total,
          speed: speed ?? 0,
          eta: eta == null ? null : Duration(seconds: eta),
        ));
        return;
      }
      if (line.startsWith('ERROR:')) errors.add(line.substring(6).trim());
    }

    process.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen(onLine);
    process.stderr
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen(onLine);

    final code = await process.exitCode;
    _running.remove(item.id);
    final stopped = _stopping.remove(item.id);

    if (!stopped) {
      if (code == 0) {
        var size = 0;
        final path = finalPath;
        if (path != null) {
          try {
            size = await File(path).length();
          } catch (_) {}
        }
        final name = path?.split(sep).last;
        _listener(item.id, EngineEvent(
          status: DownloadStatus.completed,
          filePath: path,
          filename: name,
          total: size > 0 ? size : null,
          received: size > 0 ? size : null,
          speed: 0,
        ));
      } else {
        _listener(item.id, EngineEvent(
          status: DownloadStatus.failed,
          speed: 0,
          error: errors.isNotEmpty ? errors.last : 'yt-dlp exited with code $code.',
        ));
      }
    }
    _pump();
  }

  void _pump() {
    while (_waiting.isNotEmpty && _running.length < maxConcurrent) {
      unawaited(_spawn(_waiting.removeAt(0)));
    }
  }

  Future<void> _deletePartials(DownloadItem item) async {
    try {
      final stem = _stem(item);
      await for (final e in Directory(_dirFor(item)).list()) {
        final name = e.uri.pathSegments.last;
        if (name.startsWith(stem) && (name.endsWith('.part') || name.contains('.part-') || name.endsWith('.ytdl'))) {
          await e.delete();
        }
      }
    } catch (_) {}
  }

  /// Stops every process, for app shutdown. Partial files are kept.
  Future<void> dispose() async {
    for (final id in _running.keys.toList()) {
      await _stop(id);
    }
  }
}
