import 'dart:async';
import 'dart:developer';

import 'package:Bloomee/core/models/exported.dart';
import 'package:Bloomee/services/db/db_provider.dart';
import 'package:Bloomee/services/db/listening_event.dart';
import 'package:Bloomee/services/player/player_engine.dart';

/// Counts the time a track is actually playing (not paused or buffering).
class ListeningTracker {
  ListeningTracker(this._engine, this._currentTrack) {
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
  }

  final PlayerEngine _engine;
  final Track? Function() _currentTrack;
  final Stopwatch _clock = Stopwatch()..start();
  late final Timer _timer;

  ListeningEventDB? _event;
  int _ms = 0;
  int _savedMs = 0;
  bool _wasPlaying = false;
  Duration _lastPosition = Duration.zero;

  void _tick() {
    final gap = _clock.elapsedMilliseconds;
    _clock.reset();

    final track = _currentTrack();
    final playing = _engine.playing && _engine.state == EngineState.ready;
    final position = _engine.position;

    // Cap the gap so that a sleeping computer is not counted.
    if (playing && _wasPlaying) _ms += gap.clamp(0, 5000).toInt();

    final length =
        track?.durationMs?.toInt() ?? _engine.duration.inMilliseconds;
    final restarted = length > 0 &&
        _lastPosition.inMilliseconds >= length - 3000 &&
        position.inSeconds < 3;

    if (_event != null && (track?.id != _event!.mediaId ||
            restarted ||
            _event!.startedAt.day != DateTime.now().day)) {
      _save();
      _event = null;
    }

    if (_event == null && playing && track != null) {
      _event = ListeningEventDB()
        ..startedAt = DateTime.now()
        ..mediaId = track.id
        ..title = track.title
        ..artists = track.artists.map((a) => a.name).toList();
      _ms = 0;
      _savedMs = 0;
    }

    _wasPlaying = playing;
    _lastPosition = position;

    // Save every 10 seconds, and as soon as playback stops.
    if (_ms - _savedMs >= 10000 || (!playing && _ms != _savedMs)) _save();
  }

  Future<void> _save() async {
    final event = _event;
    if (event == null || _ms < 1000) return;
    event.listenedMs = _ms;
    _savedMs = _ms;
    try {
      final isar = await DBProvider.db;
      isar.writeTxnSync(() => isar.listeningEventDBs.putSync(event));
    } catch (e) {
      log('Failed to save listening time: $e', name: 'ListeningTracker');
    }
  }

  Future<void> dispose() async {
    _timer.cancel();
    await _save();
  }
}
