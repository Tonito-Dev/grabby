import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

import '../youtube_clients.dart';
import 'lyrics.dart';
import 'track.dart';
import 'youtube_music.dart';

/// grabby's music player. Runs as a media service, so music keeps playing
/// while browsing, in the background and with the screen off, with a media
/// notification, lock-screen controls and headphone buttons.
class Music {
  Music._();

  static MusicHandler? _handler;

  /// Platforms with a background media service.
  static bool get supported => !kIsWeb && (Platform.isAndroid || Platform.isIOS || Platform.isMacOS);

  /// The player, or null where music is not available.
  static MusicHandler? get player => _handler;

  static Future<void> init() async {
    if (!supported || _handler != null) return;
    try {
      _handler = await AudioService.init(
        builder: MusicHandler.new,
        config: const AudioServiceConfig(
          androidNotificationChannelId: 'tech.depriver.grabby.music',
          androidNotificationChannelName: 'Music playback',
          androidNotificationChannelDescription: 'Controls for the song that is playing',
          androidStopForegroundOnPause: true,
          fastForwardInterval: Duration(seconds: 10),
          rewindInterval: Duration(seconds: 10),
        ),
      );
    } catch (e) {
      debugPrint('Music player unavailable: $e');
    }
  }
}

class MusicHandler extends BaseAudioHandler with SeekHandler {
  MusicHandler() {
    _player.playbackEventStream.listen(_broadcast, onError: (Object e, StackTrace _) => _fail(e));
    _player.playingStream.listen((_) => _broadcast(_player.playbackEvent));
    _player.processingStateStream.listen((s) {
      if (s == ProcessingState.completed) _onCompleted();
    });
    _player.durationStream.listen((d) {
      final item = mediaItem.value;
      if (d != null && item != null && item.duration != d) mediaItem.add(item.copyWith(duration: d));
    });
    _configureSession();
  }

  final _player = AudioPlayer();
  final _yt = YoutubeExplode();
  final _tracks = <Track>[];
  int _index = -1;
  int _token = 0;
  final _streamCache = <String, (Uri, DateTime)>{};
  AudioServiceRepeatMode _repeat = AudioServiceRepeatMode.none;
  bool _shuffle = false;
  List<int> _order = const [];
  Timer? _sleepTimer;
  bool _sleepAtEnd = false;

  /// The downloaded file for a YouTube song, if it is on the phone (set by
  /// the app from Downloads). Such songs play offline.
  String? Function(Track track)? localFile;

  /// Keep going with YouTube's recommendations when the queue runs out,
  /// like YouTube Music's autoplay.
  bool autoplay = true;

  /// True while the queue is a YouTube radio (songs picked by YouTube).
  final radioMode = ValueNotifier<bool>(false);
  Future<void>? _radioFetch;

  /// Friendly error messages for the UI.
  final errors = StreamController<String>.broadcast();

  /// When the sleep timer stops playback (null when off).
  final sleepAt = ValueNotifier<DateTime?>(null);

  Stream<Duration> get position => _player.positionStream;
  Duration get currentPosition => _player.position;
  Track? get current => _index >= 0 && _index < _tracks.length ? _tracks[_index] : null;
  List<Track> get tracks => List.unmodifiable(_tracks);
  int get index => _index;
  bool get shuffle => _shuffle;
  AudioServiceRepeatMode get repeat => _repeat;

  Future<void> _configureSession() async {
    final session = await AudioSession.instance;
    await session.configure(const AudioSessionConfiguration.music());
  }

  // ── Queue ─────────────────────────────────────────────────────────────

  /// Replaces the queue with [list] and starts playing at [start].
  Future<void> playTracks(List<Track> list, {int start = 0}) async {
    if (list.isEmpty) return;
    radioMode.value = false;
    _failures = 0;
    _tracks
      ..clear()
      ..addAll(list);
    _reorder(keepFirst: start);
    _publishQueue();
    await _load(start);
  }

  /// Plays [seed], then the songs YouTube Music's algorithm picks to follow
  /// it (its radio), not the rest of the search results.
  Future<void> playRadio(Track seed) async {
    await playTracks([seed]);
    radioMode.value = seed.isYouTube;
    if (seed.isYouTube) await _extendWithRadio(seed);
  }

  /// Appends YouTube's "up next" songs for [seed] that are not queued yet.
  Future<void> _extendWithRadio(Track seed) {
    return _radioFetch ??= () async {
      try {
        final more = await YouTubeMusic.radio(seed.ref);
        final fresh = more.where((t) => !_tracks.contains(t)).toList();
        if (fresh.isEmpty) return;
        final from = _tracks.length;
        _tracks.addAll(fresh);
        final added = List<int>.generate(fresh.length, (i) => from + i);
        if (_shuffle) added.shuffle();
        _order = [..._order, ...added];
        _publishQueue();
      } finally {
        _radioFetch = null;
      }
    }();
  }

  /// Near the end of a YouTube queue, fetch more songs in the background.
  void _maybeExtend() {
    final t = current;
    if (!autoplay || t == null || !t.isYouTube || _repeat != AudioServiceRepeatMode.none) return;
    final left = _order.length - 1 - _order.indexOf(_index);
    if (left <= 2) unawaited(_extendWithRadio(t));
  }

  /// Plays [track] right after the current one.
  void playNext(Track track) {
    if (_index < 0) {
      playTracks([track]);
      return;
    }
    _tracks.remove(track);
    final at = math.min(_index + 1, _tracks.length);
    _tracks.insert(at, track);
    _index = _tracks.indexOf(current ?? track);
    _reorder(keepFirst: _index);
    _publishQueue();
  }

  /// Adds [track] to the end of the queue.
  void enqueue(Track track) {
    if (_index < 0) {
      playTracks([track]);
      return;
    }
    if (_tracks.contains(track)) return;
    _tracks.add(track);
    _reorder(keepFirst: _index);
    _publishQueue();
  }

  @override
  Future<void> removeQueueItemAt(int index) async {
    if (index < 0 || index >= _tracks.length || index == _index) return;
    _tracks.removeAt(index);
    if (index < _index) _index--;
    _reorder(keepFirst: _index);
    _publishQueue();
  }

  void _publishQueue() {
    queue.add([for (final t in _tracks) t.toMediaItem()]);
    _broadcast(_player.playbackEvent);
  }

  /// Play order: in sequence, or shuffled with the current song first.
  void _reorder({required int keepFirst}) {
    final all = List<int>.generate(_tracks.length, (i) => i);
    if (!_shuffle) {
      _order = all;
      return;
    }
    all.remove(keepFirst);
    all.shuffle();
    _order = [if (keepFirst >= 0 && keepFirst < _tracks.length) keepFirst, ...all];
  }

  int? _step(int dir) {
    if (_tracks.isEmpty) return null;
    final pos = _order.indexOf(_index);
    var next = pos + dir;
    if (next < 0 || next >= _order.length) {
      if (_repeat != AudioServiceRepeatMode.all) return null;
      next = (next + _order.length) % _order.length;
    }
    return _order[next];
  }

  // ── Loading ───────────────────────────────────────────────────────────

  Future<void> _load(int i, {bool play = true}) async {
    if (i < 0 || i >= _tracks.length) return;
    final token = ++_token;
    _index = i;
    final track = _tracks[i];
    mediaItem.add(track.toMediaItem());
    // Lyrics are fetched (and saved) as the song starts, not when opened.
    LyricsService.prefetch(track);
    playbackState.add(playbackState.value.copyWith(
      processingState: AudioProcessingState.loading,
      playing: play,
      queueIndex: i,
      updatePosition: Duration.zero,
      errorMessage: null,
    ));
    try {
      final source = await _sourceFor(track);
      if (token != _token) return;
      await _player.setAudioSource(source);
      if (token != _token) return;
      _failures = 0;
      if (play) unawaited(_player.play());
      _maybeExtend();
      _prefetchNext();
    } catch (e) {
      if (token == _token) _fail(e);
    }
  }

  Future<AudioSource> _sourceFor(Track t) async {
    final tag = t.toMediaItem();
    if (t.source == TrackSource.file) {
      if (!File(t.ref).existsSync()) throw const FileSystemException('This song was moved or deleted.');
      return AudioSource.file(t.ref, tag: tag);
    }
    // Already downloaded: play the file on the phone, no streaming.
    final local = localFile?.call(t);
    if (local != null && File(local).existsSync()) return AudioSource.file(local, tag: tag);
    return AudioSource.uri(await _streamUrl(t.ref), tag: tag);
  }

  /// The best audio-only stream for a YouTube video. Links last for hours,
  /// so they are cached briefly to make skipping back instant.
  Future<Uri> _streamUrl(String videoId) async {
    final cached = _streamCache[videoId];
    if (cached != null && DateTime.now().difference(cached.$2) < const Duration(hours: 2)) return cached.$1;
    var audio = await youtubeAudioStreams(_yt, VideoId(videoId));
    // Apple's player cannot decode WebM / Opus.
    if (Platform.isIOS || Platform.isMacOS) {
      final mp4 = audio.where((s) => s.container == StreamContainer.mp4).toList();
      if (mp4.isNotEmpty) audio = mp4;
    }
    if (audio.isEmpty) throw Exception('YouTube has no audio for this song.');
    audio.sort((a, b) => b.bitrate.compareTo(a.bitrate));
    final url = audio.first.url;
    _streamCache[videoId] = (url, DateTime.now());
    return url;
  }

  void _prefetchNext() {
    final next = _step(1);
    if (next == null) return;
    final t = _tracks[next];
    if (t.isYouTube && localFile?.call(t) == null) unawaited(_streamUrl(t.ref).then((_) {}, onError: (_) {}));
    LyricsService.prefetch(t);
  }

  // ── Transport ─────────────────────────────────────────────────────────

  @override
  Future<void> play() async {
    if (_player.processingState == ProcessingState.idle && current != null) return _load(_index);
    if (_player.processingState == ProcessingState.completed) await _player.seek(Duration.zero);
    unawaited(_player.play());
  }

  @override
  Future<void> pause() => _player.pause();

  Future<void> toggle() => _player.playing ? pause() : play();

  @override
  Future<void> seek(Duration position) => _player.seek(position);

  @override
  Future<void> skipToNext() async {
    var next = _step(1);
    if (next == null && await _autoplayMore()) next = _step(1);
    if (next != null) await _load(next, play: true);
  }

  /// At the very end of a YouTube queue: waits for YouTube's next songs.
  Future<bool> _autoplayMore() async {
    final t = current;
    if (!autoplay || t == null || !t.isYouTube) return false;
    final before = _tracks.length;
    await _extendWithRadio(t);
    return _tracks.length > before;
  }

  @override
  Future<void> skipToPrevious() async {
    if (_player.position > const Duration(seconds: 3)) return _player.seek(Duration.zero);
    final prev = _step(-1);
    if (prev != null) {
      await _load(prev, play: true);
    } else {
      await _player.seek(Duration.zero);
    }
  }

  @override
  Future<void> skipToQueueItem(int index) => _load(index, play: true);

  @override
  Future<void> setRepeatMode(AudioServiceRepeatMode repeatMode) async {
    _repeat = repeatMode == AudioServiceRepeatMode.group ? AudioServiceRepeatMode.all : repeatMode;
    await _player.setLoopMode(_repeat == AudioServiceRepeatMode.one ? LoopMode.one : LoopMode.off);
    playbackState.add(playbackState.value.copyWith(repeatMode: _repeat));
  }

  /// none → all → one → none.
  Future<void> cycleRepeat() => setRepeatMode(switch (_repeat) {
        AudioServiceRepeatMode.none => AudioServiceRepeatMode.all,
        AudioServiceRepeatMode.all => AudioServiceRepeatMode.one,
        _ => AudioServiceRepeatMode.none,
      });

  @override
  Future<void> setShuffleMode(AudioServiceShuffleMode shuffleMode) async {
    _shuffle = shuffleMode != AudioServiceShuffleMode.none;
    _reorder(keepFirst: _index);
    playbackState.add(playbackState.value.copyWith(shuffleMode: shuffleMode));
  }

  Future<void> toggleShuffle() =>
      setShuffleMode(_shuffle ? AudioServiceShuffleMode.none : AudioServiceShuffleMode.all);

  @override
  Future<void> setSpeed(double speed) => _player.setSpeed(speed);

  /// Stops playback and hides the player everywhere.
  @override
  Future<void> stop() async {
    _token++;
    setSleepTimer(null);
    await _player.stop();
    _index = -1;
    _tracks.clear();
    queue.add(const []);
    mediaItem.add(null);
    playbackState.add(playbackState.value.copyWith(
      processingState: AudioProcessingState.idle,
      playing: false,
    ));
    await super.stop();
  }

  @override
  Future<void> onTaskRemoved() async {
    // Swiping grabby away keeps music going only while it plays.
    if (!_player.playing) await stop();
  }

  void _onCompleted() {
    if (_sleepAtEnd) {
      setSleepTimer(null);
      _player.pause();
      _player.seek(Duration.zero);
      return;
    }
    final next = _step(1);
    if (next != null) {
      _load(next);
      return;
    }
    _autoplayMore().then((more) {
      final n = more ? _step(1) : null;
      if (n != null) {
        _load(n);
      } else {
        _player.pause();
        _player.seek(Duration.zero);
      }
    });
  }

  // ── Sleep timer ───────────────────────────────────────────────────────

  /// Pauses after [after]; [Duration.zero] means at the end of this song;
  /// null turns the timer off.
  void setSleepTimer(Duration? after) {
    _sleepTimer?.cancel();
    _sleepTimer = null;
    _sleepAtEnd = after == Duration.zero;
    if (after == null || after == Duration.zero) {
      sleepAt.value = null;
      return;
    }
    sleepAt.value = DateTime.now().add(after);
    _sleepTimer = Timer(after, () {
      sleepAt.value = null;
      _player.pause();
    });
  }

  bool get sleepsAtEndOfSong => _sleepAtEnd;

  // ── State ─────────────────────────────────────────────────────────────

  void _broadcast(PlaybackEvent event) {
    final playing = _player.playing;
    final loading = playbackState.value.processingState == AudioProcessingState.loading &&
        _player.processingState == ProcessingState.idle;
    playbackState.add(playbackState.value.copyWith(
      controls: [
        MediaControl.skipToPrevious,
        if (playing) MediaControl.pause else MediaControl.play,
        MediaControl.skipToNext,
        MediaControl.stop,
      ],
      systemActions: const {MediaAction.seek, MediaAction.seekForward, MediaAction.seekBackward},
      androidCompactActionIndices: const [0, 1, 2],
      processingState: loading
          ? AudioProcessingState.loading
          : const {
              ProcessingState.idle: AudioProcessingState.idle,
              ProcessingState.loading: AudioProcessingState.loading,
              ProcessingState.buffering: AudioProcessingState.buffering,
              ProcessingState.ready: AudioProcessingState.ready,
              ProcessingState.completed: AudioProcessingState.completed,
            }[_player.processingState]!,
      playing: playing,
      updatePosition: _player.position,
      bufferedPosition: _player.bufferedPosition,
      speed: _player.speed,
      queueIndex: _index < 0 ? null : _index,
      repeatMode: _repeat,
      shuffleMode: _shuffle ? AudioServiceShuffleMode.all : AudioServiceShuffleMode.none,
    ));
  }

  /// Songs that failed in a row; skipping stops after a few so a dead
  /// connection or a YouTube block does not race through the whole queue.
  int _failures = 0;
  static const _maxSkips = 3;

  void _fail(Object e) {
    final s = e.toString();
    final offline = s.contains('SocketException') || s.contains('Failed host lookup') || s.contains('TimeoutException');
    final message = switch (s) {
      _ when s.contains('SocketException') || s.contains('Failed host lookup') || s.contains('TimeoutException') =>
        'No connection. Check your internet and try again.',
      _ when s.contains('VideoUnplayable') || s.contains('unavailable') => 'This song is not available on YouTube.',
      _ when e is FileSystemException => 'This song was moved or deleted.',
      _ when s.contains('403') => 'YouTube is blocking playback right now. Try again later.',
      _ => 'Could not play this song.',
    };
    playbackState.add(playbackState.value.copyWith(
      processingState: AudioProcessingState.idle,
      playing: false,
      errorMessage: message,
    ));

    // Move on to the next song, like any music app. Offline, the next one
    // only helps if it is on the phone, so that case is left to the user.
    _failures++;
    final failed = current;
    final token = _token;
    final canSkip = !offline && _failures <= _maxSkips && (_step(1) != null || (autoplay && (failed?.isYouTube ?? false)));
    if (!canSkip) {
      errors.add(_failures > _maxSkips ? '$message Stopped after several songs failed.' : message);
      return;
    }
    final name = failed == null ? 'this song' : '"${failed.title}"';
    errors.add('Could not play $name. Playing the next song.');
    Future.delayed(const Duration(milliseconds: 1200), () {
      // The user picked something else meanwhile: leave it alone.
      if (token == _token) skipToNext();
    });
  }
}
