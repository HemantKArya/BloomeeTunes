#ifndef FLUTTER_PLUGIN_AUDIO_SERVICE_WIN_PLUGIN_H_
#define FLUTTER_PLUGIN_AUDIO_SERVICE_WIN_PLUGIN_H_

#include <flutter/binary_messenger.h>
#include <flutter/method_channel.h>
#include <flutter/plugin_registrar_windows.h>

#include <memory>

namespace audio_service_win {

class PlatformDispatcher;
class SmtcSession;

// Bridges the `audio_service_win` method channel to an SmtcSession.
//
// Channel API (Dart -> native), all on the platform thread:
//   initialize  {appId}
//   setMetadata {id, title, artist, album, artUrl?, artPath?, durationMs}
//   setPlayback {status, positionMs, durationMs, rate, canPlay, canPause,
//                canNext, canPrevious, canStop, canFastForward, canRewind}
//   clear
// Events (native -> Dart):
//   onButton    "play" | "pause" | "next" | "previous" | "stop" |
//               "fastForward" | "rewind"
//   onSeek      position in ms
class AudioServiceWinPlugin : public flutter::Plugin {
 public:
  static void RegisterWithRegistrar(flutter::PluginRegistrarWindows* registrar);

  explicit AudioServiceWinPlugin(flutter::BinaryMessenger* messenger);
  ~AudioServiceWinPlugin() override;

  AudioServiceWinPlugin(const AudioServiceWinPlugin&) = delete;
  AudioServiceWinPlugin& operator=(const AudioServiceWinPlugin&) = delete;

  void HandleMethodCall(
      const flutter::MethodCall<flutter::EncodableValue>& method_call,
      std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result);

 private:
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
  std::shared_ptr<PlatformDispatcher> dispatcher_;
  std::shared_ptr<SmtcSession> session_;
};

}  // namespace audio_service_win

#endif  // FLUTTER_PLUGIN_AUDIO_SERVICE_WIN_PLUGIN_H_
