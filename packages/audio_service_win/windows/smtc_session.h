#ifndef FLUTTER_PLUGIN_AUDIO_SERVICE_WIN_SMTC_SESSION_H_
#define FLUTTER_PLUGIN_AUDIO_SERVICE_WIN_SMTC_SESSION_H_

#include <windows.h>

#include <winrt/Windows.Foundation.h>
#include <winrt/Windows.Media.Playback.h>
#include <winrt/Windows.Media.h>
#include <winrt/Windows.Storage.Streams.h>

#include <chrono>
#include <cstdint>
#include <functional>
#include <memory>
#include <optional>
#include <string>

#include "platform_dispatcher.h"

namespace audio_service_win {

// What the app wants the system media overlay to show.
struct MediaMetadata {
  std::wstring id;
  std::wstring title;
  std::wstring artist;
  std::wstring album;
  std::wstring art_url;   // http(s) artwork, or empty.
  // Local artwork file, or empty. audio_service downloads remote artwork and
  // re-sends the same item with the cached file, so for one track this may
  // go from empty to a path without the item changing.
  std::wstring art_path;

  // Same track (ignores the artwork file, which may arrive later).
  bool SameItem(const MediaMetadata& o) const {
    return id == o.id && title == o.title && artist == o.artist &&
           album == o.album && art_url == o.art_url;
  }
};

enum class PlaybackStatus { kPlaying, kPaused, kStopped, kChanging };

struct PlaybackInfo {
  PlaybackStatus status = PlaybackStatus::kPaused;
  int64_t position_ms = 0;
  int64_t duration_ms = 0;  // 0 = unknown.
  double rate = 1.0;
  bool can_play = true;
  bool can_pause = true;
  bool can_next = true;
  bool can_previous = true;
  bool can_stop = false;
  bool can_fast_forward = false;
  bool can_rewind = false;
};

// Owns the System Media Transport Controls (SMTC) integration.
//
// Threading contract: every public method, and every SMTC call, runs on the
// platform thread. Nothing here blocks: there are no locks, no waits on async
// operations and no background threads touching SMTC. Work that completes
// elsewhere (SMTC events, local artwork loading) is handed back through the
// PlatformDispatcher.
//
// Errors are returned (or logged), never thrown: the media overlay is
// cosmetic and must never crash or stall the app.
//
// Must be owned by a std::shared_ptr (event handlers hold weak references).
class SmtcSession : public std::enable_shared_from_this<SmtcSession> {
 public:
  // Delivers an SMTC event (button press, seek request) to Dart. Always
  // invoked on the platform thread.
  using EventSink =
      std::function<void(const std::string& event, int64_t seek_position_ms)>;

  SmtcSession(std::shared_ptr<PlatformDispatcher> dispatcher, EventSink sink);
  ~SmtcSession();

  SmtcSession(const SmtcSession&) = delete;
  SmtcSession& operator=(const SmtcSession&) = delete;

  void Initialize(std::wstring app_id);

  // Returns an error message on failure.
  std::optional<std::string> SetMetadata(const MediaMetadata& metadata,
                                         int64_t duration_ms);
  std::optional<std::string> SetPlayback(const PlaybackInfo& info);
  std::optional<std::string> Clear();

 private:
  // Tracks what SMTC currently shows so each setter (a cross-process call)
  // only runs when its value actually changes.
  struct AppliedState {
    std::optional<bool> enabled;
    std::optional<winrt::Windows::Media::MediaPlaybackStatus> status;
    std::optional<bool> can_play, can_pause, can_next, can_previous, can_stop,
        can_fast_forward, can_rewind;
    std::optional<double> rate;

    bool has_metadata = false;
    MediaMetadata metadata;

    // Timeline as last published; consumers extrapolate from it.
    bool has_timeline = false;
    int64_t duration_ms = 0;
    int64_t position_ms = 0;
    bool advancing = false;
    double timeline_rate = 1.0;
    std::chrono::steady_clock::time_point published_at{};
  };

  bool EnsureCreated();
  void Release();
  void SetEnabled(bool enabled);
  void PublishTimeline(int64_t duration_ms, int64_t position_ms,
                       bool advancing, double rate, bool force);
  int64_t ExpectedPositionMs(std::chrono::steady_clock::time_point now) const;
  void LoadLocalArtwork(const std::wstring& path, uint64_t generation);
  void ApplyArtwork(
      uint64_t generation,
      const winrt::Windows::Storage::Streams::RandomAccessStreamReference&
          artwork);

  std::shared_ptr<PlatformDispatcher> dispatcher_;
  EventSink sink_;
  std::wstring app_id_;

  winrt::Windows::Media::Playback::MediaPlayer player_{nullptr};
  winrt::Windows::Media::SystemMediaTransportControls smtc_{nullptr};
  winrt::Windows::Media::SystemMediaTransportControlsDisplayUpdater updater_{
      nullptr};
  winrt::Windows::Media::SystemMediaTransportControls::ButtonPressed_revoker
      button_revoker_;
  winrt::Windows::Media::SystemMediaTransportControls::
      PlaybackPositionChangeRequested_revoker seek_revoker_;
  // SMTC is unavailable on this system (e.g. Windows "N" editions without the
  // Media Feature Pack). Don't retry on every call.
  bool unavailable_ = false;

  AppliedState applied_;
  // Bumped on every metadata change/clear so late artwork from a previous
  // track is discarded.
  uint64_t art_generation_ = 0;
};

}  // namespace audio_service_win

#endif  // FLUTTER_PLUGIN_AUDIO_SERVICE_WIN_SMTC_SESSION_H_
