import 'dart:developer';

import 'package:audio_service_platform_interface/audio_service_platform_interface.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Windows implementation of `audio_service`, backed by the System Media
/// Transport Controls (the media overlay / lock screen / hardware media keys).
///
/// Design notes:
/// * The media overlay is cosmetic: no failure here may ever break playback,
///   so every native call is guarded and errors are only logged.
/// * Apps update the playback state very often (buffer progress, position
///   ticks). Only updates that change what the overlay shows cross the
///   platform channel; normal playback progress is extrapolated by Windows
///   from the last published position.
class AudioServiceWin extends AudioServicePlatform {
  AudioServiceWin({@visibleForTesting MethodChannel? channel})
      : _channel = channel ?? const MethodChannel('audio_service_win');

  static void registerWith() {
    AudioServicePlatform.instance = AudioServiceWin();
  }

  final MethodChannel _channel;
  AudioHandlerCallbacks? _callbacks;
  bool _channelHandlerInstalled = false;

  /// A position differing from the extrapolated one by more than this is a
  /// seek/jump and is published; smaller differences are normal progress.
  static const int _positionToleranceMs = 1000;

  /// Duration of the current item in ms (0 = unknown/live).
  int _durationMs = 0;

  /// Last metadata given by audio_service, and whether native has it.
  Map<String, Object?>? _metadata;
  bool _metadataSent = false;

  /// Last playback state sent (without position) and its position anchor.
  Map<String, Object?>? _playback;
  int _anchorPositionMs = 0;
  bool _anchorAdvancing = false;
  double _anchorRate = 1.0;
  final Stopwatch _sinceAnchor = Stopwatch();

  @override
  Future<void> configure(ConfigureRequest request) async {
    if (!_channelHandlerInstalled) {
      _channel.setMethodCallHandler(_handleNativeEvent);
      _channelHandlerInstalled = true;
    }
    await _invoke('initialize', {
      'appId': request.config.androidNotificationChannelId ?? '',
    });
  }

  @override
  void setHandlerCallbacks(AudioHandlerCallbacks callbacks) {
    _callbacks = callbacks;
  }

  @override
  Future<void> setMediaItem(SetMediaItemRequest request) async {
    final item = request.mediaItem;
    _durationMs = item.duration?.inMilliseconds ?? 0;

    final art = item.artUri;
    // audio_service downloads remote artwork and re-sends the item with the
    // cached file; prefer that local file over letting Windows fetch the URL.
    String? artPath;
    final cached = item.extras?['artCacheFile'];
    if (cached is String && cached.isNotEmpty) {
      artPath = cached;
    } else if (art != null && art.scheme == 'file') {
      artPath = art.toFilePath(windows: true);
    }
    final isWeb = art != null && (art.scheme == 'http' || art.scheme == 'https');

    final metadata = <String, Object?>{
      'id': item.id,
      'title': item.title,
      'artist': item.artist ?? '',
      'album': item.album ?? '',
      'artUrl': isWeb ? art.toString() : null,
      'artPath': artPath,
      'durationMs': _durationMs,
    };
    if (_metadataSent && mapEquals(metadata, _metadata)) return;
    _metadata = metadata;
    // A new track restarts the native timeline: always republish the next
    // playback state so the overlay picks up the real position.
    _playback = null;
    await _sendMetadata();
  }

  Future<void> _sendMetadata() async {
    final metadata = _metadata;
    if (metadata == null) return;
    _metadataSent = true;
    await _invoke('setMetadata', metadata);
  }

  @override
  Future<void> setState(SetStateRequest request) async {
    final s = request.state;

    // After stopService the overlay was cleared; show the track again as soon
    // as playback resumes, even if the media item itself did not change.
    if (!_metadataSent &&
        s.processingState != AudioProcessingStateMessage.idle) {
      await _sendMetadata();
    }

    // 0 playing, 1 paused, 3 loading/buffering ("changing").
    final int status;
    if (s.playing &&
        (s.processingState == AudioProcessingStateMessage.loading ||
            s.processingState == AudioProcessingStateMessage.buffering)) {
      status = 3;
    } else {
      status = s.playing ? 0 : 1;
    }
    final rate = s.speed > 0 ? s.speed : 1.0;
    final advancing = status == 0;

    // Current position = reported position + time since it was reported.
    var positionMs = s.updatePosition.inMilliseconds;
    if (advancing) {
      final elapsed = DateTime.now().difference(s.updateTime).inMilliseconds;
      if (elapsed > 0) positionMs += (elapsed * rate).round();
    }
    if (_durationMs > 0 && positionMs > _durationMs) positionMs = _durationMs;
    if (positionMs < 0) positionMs = 0;

    final controls = s.controls.map((c) => c.action).toSet();
    final actions = s.systemActions;
    final playback = <String, Object?>{
      'status': status,
      'durationMs': _durationMs,
      'rate': rate,
      'canPlay': true,
      'canPause': true,
      'canNext': controls.contains(MediaActionMessage.skipToNext),
      'canPrevious': controls.contains(MediaActionMessage.skipToPrevious),
      'canStop': controls.contains(MediaActionMessage.stop),
      'canFastForward': controls.contains(MediaActionMessage.fastForward) ||
          actions.contains(MediaActionMessage.fastForward),
      'canRewind': controls.contains(MediaActionMessage.rewind) ||
          actions.contains(MediaActionMessage.rewind),
    };

    if (mapEquals(playback, _playback) &&
        (positionMs - _expectedPositionMs()).abs() <= _positionToleranceMs) {
      return; // Nothing the overlay shows has changed.
    }

    _playback = playback;
    _anchorPositionMs = positionMs;
    _anchorAdvancing = advancing;
    _anchorRate = rate;
    _sinceAnchor
      ..reset()
      ..start();
    await _invoke('setPlayback', {...playback, 'positionMs': positionMs});
  }

  int _expectedPositionMs() {
    if (!_anchorAdvancing) return _anchorPositionMs;
    return _anchorPositionMs +
        (_sinceAnchor.elapsedMilliseconds * _anchorRate).round();
  }

  @override
  Future<void> stopService(StopServiceRequest request) async {
    _metadataSent = false;
    _playback = null;
    await _invoke('clear');
  }

  // Not applicable on Windows. Overridden because the platform interface
  // throws UnimplementedError for them.
  @override
  Future<void> setQueue(SetQueueRequest request) async {}

  @override
  Future<void> setAndroidPlaybackInfo(
      SetAndroidPlaybackInfoRequest request) async {}

  @override
  Future<void> androidForceEnableMediaButtons(
      AndroidForceEnableMediaButtonsRequest request) async {}

  @override
  Future<void> notifyChildrenChanged(
      NotifyChildrenChangedRequest request) async {}

  /// The overlay is cosmetic, so native failures are logged, never thrown.
  Future<void> _invoke(String method, [Map<String, Object?>? args]) async {
    try {
      await _channel.invokeMethod<void>(method, args);
    } on PlatformException catch (e) {
      log('$method failed: ${e.code} ${e.message}', name: 'audio_service_win');
    } on MissingPluginException {
      // Native side not registered for this engine (e.g. a secondary window).
    } catch (e) {
      log('$method failed: $e', name: 'audio_service_win');
    }
  }

  Future<void> _handleNativeEvent(MethodCall call) async {
    final callbacks = _callbacks;
    if (callbacks == null) return;
    try {
      switch (call.method) {
        case 'onSeek':
          final ms = (call.arguments as num).toInt();
          await callbacks.seek(SeekRequest(position: Duration(milliseconds: ms)));
        case 'onButton':
          switch (call.arguments) {
            case 'play':
              await callbacks.play(const PlayRequest());
            case 'pause':
              await callbacks.pause(const PauseRequest());
            case 'stop':
              await callbacks.stop(const StopRequest());
            case 'next':
              await callbacks.skipToNext(const SkipToNextRequest());
            case 'previous':
              await callbacks.skipToPrevious(const SkipToPreviousRequest());
            case 'fastForward':
              await callbacks.fastForward(const FastForwardRequest());
            case 'rewind':
              await callbacks.rewind(const RewindRequest());
          }
      }
    } catch (e, st) {
      // An app handler failing must not surface as a platform-channel error.
      log('Handling ${call.method} failed: $e',
          name: 'audio_service_win', stackTrace: st);
    }
  }
}
