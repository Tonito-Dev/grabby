import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../models/download_item.dart';
import 'download_manager.dart';

/// Local WebSocket server for the grabby browser extension (desktop).
///
/// Speaks the same protocol as the original Go server, so the existing
/// extension works unchanged:
/// * `ws://localhost:9614/ws` receives `{url, filename, headers, cookies,
///   referer, downloadId}` and answers `{status: "queued", id}`.
/// * When a download finishes, `{type: "complete", id, downloadId}` is
///   broadcast so the extension can remove the browser's duplicate.
/// * `GET /ping` answers `{"status":"ok","app":"grabby"}`.
class ExtensionServer {
  ExtensionServer(this.manager, {this.onDownloadQueued});

  final DownloadManager manager;
  final void Function()? onDownloadQueued;
  static const port = 9614;

  HttpServer? _server;
  final Set<WebSocket> _sockets = {};
  final Map<String, int> _browserIds = {};
  StreamSubscription<DownloadItem>? _finishedSub;

  bool get isRunning => _server != null;

  Future<void> start() async {
    if (_server != null) return;
    try {
      // Loopback only: nothing outside this computer can reach it.
      _server = await HttpServer.bind(InternetAddress.loopbackIPv4, port);
    } on SocketException {
      return; // Port busy (for example another instance): stay quiet.
    }
    _finishedSub = manager.finished.listen(_onFinished);
    _server!.listen(_handle, onError: (_) {});
  }

  Future<void> stop() async {
    await _finishedSub?.cancel();
    _finishedSub = null;
    for (final s in _sockets.toList()) {
      await s.close();
    }
    _sockets.clear();
    await _server?.close(force: true);
    _server = null;
  }

  Future<void> _handle(HttpRequest req) async {
    final path = req.uri.path;
    if (path == '/ping') {
      req.response
        ..headers.set('Access-Control-Allow-Origin', '*')
        ..headers.contentType = ContentType.json
        ..write('{"status":"ok","app":"grabby"}');
      await req.response.close();
      return;
    }
    if (path == '/ws' && WebSocketTransformer.isUpgradeRequest(req)) {
      final ws = await WebSocketTransformer.upgrade(req);
      ws.pingInterval = const Duration(seconds: 30);
      _sockets.add(ws);
      ws.listen(
        (msg) => _onMessage(ws, msg),
        onDone: () => _sockets.remove(ws),
        onError: (_) => _sockets.remove(ws),
        cancelOnError: true,
      );
      return;
    }
    req.response.statusCode = HttpStatus.notFound;
    await req.response.close();
  }

  Future<void> _onMessage(WebSocket ws, dynamic msg) async {
    if (msg is! String) return;
    Map<String, dynamic> data;
    try {
      data = jsonDecode(msg) as Map<String, dynamic>;
    } catch (_) {
      return;
    }
    final url = (data['url'] as String?)?.trim() ?? '';
    if (url.isEmpty) return;

    final headers = <String, String>{
      ...?(data['headers'] as Map?)?.map((k, v) => MapEntry('$k', '$v')),
    };
    final cookies = data['cookies'] as String?;
    final referer = data['referer'] as String?;
    if (cookies != null && cookies.isNotEmpty) headers['Cookie'] = cookies;
    if (referer != null && referer.isNotEmpty) headers['Referer'] = referer;

    try {
      final item = await manager.addUrl(url, filename: data['filename'] as String?, headers: headers);
      final browserId = (data['downloadId'] as num?)?.toInt() ?? 0;
      if (browserId > 0) _browserIds[item.id] = browserId;
      ws.add(jsonEncode({'status': 'queued', 'id': item.id}));
      onDownloadQueued?.call();
    } catch (e) {
      ws.add(jsonEncode({'status': 'error', 'error': '$e'}));
    }
  }

  void _onFinished(DownloadItem item) {
    final browserId = _browserIds.remove(item.id);
    if (browserId == null) return;
    final payload = jsonEncode({'type': 'complete', 'id': item.id, 'downloadId': browserId});
    for (final s in _sockets.toList()) {
      try {
        s.add(payload);
      } catch (_) {
        _sockets.remove(s);
      }
    }
  }
}
