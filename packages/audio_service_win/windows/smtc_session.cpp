#include "smtc_session.h"

#include <winrt/Windows.Storage.h>

#include <algorithm>
#include <cmath>
#include <exception>
#include <iostream>
#include <utility>

namespace audio_service_win {

namespace {

namespace wm = winrt::Windows::Media;
namespace wf = winrt::Windows::Foundation;
namespace ws = winrt::Windows::Storage;
namespace wss = winrt::Windows::Storage::Streams;

// A position differing from the extrapolated one by more than this is a
// discontinuity (seek, restart) and is republished; smaller differences are
// normal playback progress that consumers extrapolate themselves.
constexpr int64_t kTimelineDriftToleranceMs = 1000;

wf::TimeSpan MsToTimeSpan(int64_t ms) {
  return std::chrono::duration_cast<wf::TimeSpan>(
      std::chrono::milliseconds((std::max)(ms, int64_t{0})));
}

wm::MediaPlaybackStatus ToWinrt(PlaybackStatus status) {
  switch (status) {
    case PlaybackStatus::kPlaying:
      return wm::MediaPlaybackStatus::Playing;
    case PlaybackStatus::kStopped:
      return wm::MediaPlaybackStatus::Stopped;
    case PlaybackStatus::kChanging:
      return wm::MediaPlaybackStatus::Changing;
    case PlaybackStatus::kPaused:
    default:
      return wm::MediaPlaybackStatus::Paused;
  }
}

std::string Describe(const char* what, const std::string& detail) {
  std::string message = std::string(what) + ": " + detail;
  std::cerr << "audio_service_win: " << message << std::endl;
  return message;
}

// Runs |f|, converting any exception into an error message.
template <typename F>
std::optional<std::string> Guarded(const char* what, F&& f) {
  try {
    f();
    return std::nullopt;
  } catch (const winrt::hresult_error& e) {
    return Describe(what, winrt::to_string(e.message()));
  } catch (const std::exception& e) {
    return Describe(what, e.what());
  } catch (...) {
    return Describe(what, "unknown error");
  }
}

// Only calls |apply| when |value| differs from what SMTC already shows. The
// value is cached only after the setter succeeded, so failures are retried.
template <typename T, typename Apply>
void SetIfChanged(std::optional<T>& slot, const T& value, Apply&& apply) {
  if (slot.has_value() && *slot == value) return;
  apply(value);
  slot = value;
}

}  // namespace

SmtcSession::SmtcSession(std::shared_ptr<PlatformDispatcher> dispatcher,
                         EventSink sink)
    : dispatcher_(std::move(dispatcher)), sink_(std::move(sink)) {}

SmtcSession::~SmtcSession() { Release(); }

void SmtcSession::Initialize(std::wstring app_id) {
  app_id_ = std::move(app_id);
  if (updater_) {
    Guarded("set AppMediaId", [&] { updater_.AppMediaId(app_id_); });
  }
}

bool SmtcSession::EnsureCreated() {
  if (smtc_) return true;
  if (unavailable_) return false;

  auto error = Guarded("initialize SMTC", [&] {
    player_ = wm::Playback::MediaPlayer();
    // Required for manual SMTC control: otherwise MediaPlayer's own
    // integration also drives the controls (for a player that never plays).
    player_.CommandManager().IsEnabled(false);
    smtc_ = player_.SystemMediaTransportControls();
    updater_ = smtc_.DisplayUpdater();
    if (!app_id_.empty()) updater_.AppMediaId(app_id_);
    // Stay hidden until there is something to show (avoids a blank overlay).
    smtc_.IsEnabled(false);

    // These handlers run on thread-pool threads: they only hand the event to
    // the platform thread and never touch session state.
    auto post = [dispatcher = dispatcher_, weak = weak_from_this()](
                    std::string event, int64_t position_ms) {
      dispatcher->Post([weak, event = std::move(event), position_ms] {
        if (auto self = weak.lock()) self->sink_(event, position_ms);
      });
    };

    button_revoker_ = smtc_.ButtonPressed(
        winrt::auto_revoke,
        [post](const auto&,
               const wm::SystemMediaTransportControlsButtonPressedEventArgs&
                   args) {
          using B = wm::SystemMediaTransportControlsButton;
          switch (args.Button()) {
            case B::Play: post("play", 0); break;
            case B::Pause: post("pause", 0); break;
            case B::Next: post("next", 0); break;
            case B::Previous: post("previous", 0); break;
            case B::Stop: post("stop", 0); break;
            case B::FastForward: post("fastForward", 0); break;
            case B::Rewind: post("rewind", 0); break;
            default: break;
          }
        });

    seek_revoker_ = smtc_.PlaybackPositionChangeRequested(
        winrt::auto_revoke,
        [post](const auto&,
               const wm::PlaybackPositionChangeRequestedEventArgs& args) {
          const auto ms = std::chrono::duration_cast<std::chrono::milliseconds>(
                              args.RequestedPlaybackPosition())
                              .count();
          post("seek", ms);
        });
  });

  if (error) {
    unavailable_ = true;
    button_revoker_.revoke();
    seek_revoker_.revoke();
    updater_ = nullptr;
    smtc_ = nullptr;
    player_ = nullptr;
    return false;
  }
  applied_ = AppliedState{};
  return true;
}

void SmtcSession::Release() {
  ++art_generation_;
  button_revoker_.revoke();
  seek_revoker_.revoke();
  if (smtc_) {
    Guarded("release SMTC", [&] {
      smtc_.IsEnabled(false);
      updater_.ClearAll();
      updater_.Update();
    });
  }
  if (player_) {
    Guarded("close MediaPlayer", [&] { player_.Close(); });
  }
  updater_ = nullptr;
  smtc_ = nullptr;
  player_ = nullptr;
  applied_ = AppliedState{};
}

void SmtcSession::SetEnabled(bool enabled) {
  SetIfChanged(applied_.enabled, enabled, [&](bool v) { smtc_.IsEnabled(v); });
}

std::optional<std::string> SmtcSession::SetMetadata(
    const MediaMetadata& metadata, int64_t duration_ms) {
  if (!EnsureCreated()) return "SMTC is not available on this system";

  // Same track re-sent: once its duration is known, or with the artwork file
  // audio_service downloaded. Keep what is shown (no flicker, no position
  // reset); only apply what changed.
  if (applied_.has_metadata && applied_.metadata.SameItem(metadata)) {
    if (!metadata.art_path.empty() &&
        metadata.art_path != applied_.metadata.art_path) {
      applied_.metadata.art_path = metadata.art_path;
      LoadLocalArtwork(metadata.art_path, ++art_generation_);
    }
    return Guarded("update duration", [&] {
      PublishTimeline(duration_ms,
                      ExpectedPositionMs(std::chrono::steady_clock::now()),
                      applied_.advancing, applied_.timeline_rate, false);
    });
  }

  const uint64_t generation = ++art_generation_;
  auto error = Guarded("set metadata", [&] {
    SetEnabled(true);
    updater_.ClearAll();
    updater_.Type(wm::MediaPlaybackType::Music);
    auto music = updater_.MusicProperties();
    music.Title(metadata.title);
    music.Artist(metadata.artist);
    music.AlbumTitle(metadata.album);
    // A local file is loaded asynchronously below. A URL reference is lazy
    // (the system fetches it), so creating it here never blocks.
    if (metadata.art_path.empty() && !metadata.art_url.empty()) {
      Guarded("set artwork url", [&] {
        updater_.Thumbnail(wss::RandomAccessStreamReference::CreateFromUri(
            wf::Uri(metadata.art_url)));
      });
    }
    updater_.Update();
    // New track: the timeline restarts at 0 with the new duration.
    PublishTimeline(duration_ms, 0, applied_.advancing, applied_.timeline_rate,
                    true);
  });
  if (error) {
    // Possibly half-applied: forget it so the next call rebuilds everything.
    applied_.has_metadata = false;
    return error;
  }
  applied_.has_metadata = true;
  applied_.metadata = metadata;
  if (!metadata.art_path.empty()) {
    LoadLocalArtwork(metadata.art_path, generation);
  }
  return std::nullopt;
}

std::optional<std::string> SmtcSession::SetPlayback(const PlaybackInfo& info) {
  if (info.status == PlaybackStatus::kStopped) return Clear();
  if (!EnsureCreated()) return "SMTC is not available on this system";

  return Guarded("set playback state", [&] {
    // Only show the overlay once there is a track to show.
    if (applied_.has_metadata) SetEnabled(true);

    using Status = wm::MediaPlaybackStatus;
    SetIfChanged(applied_.status, ToWinrt(info.status),
                 [&](Status v) { smtc_.PlaybackStatus(v); });
    SetIfChanged(applied_.can_play, info.can_play,
                 [&](bool v) { smtc_.IsPlayEnabled(v); });
    SetIfChanged(applied_.can_pause, info.can_pause,
                 [&](bool v) { smtc_.IsPauseEnabled(v); });
    SetIfChanged(applied_.can_next, info.can_next,
                 [&](bool v) { smtc_.IsNextEnabled(v); });
    SetIfChanged(applied_.can_previous, info.can_previous,
                 [&](bool v) { smtc_.IsPreviousEnabled(v); });
    SetIfChanged(applied_.can_stop, info.can_stop,
                 [&](bool v) { smtc_.IsStopEnabled(v); });
    SetIfChanged(applied_.can_fast_forward, info.can_fast_forward,
                 [&](bool v) { smtc_.IsFastForwardEnabled(v); });
    SetIfChanged(applied_.can_rewind, info.can_rewind,
                 [&](bool v) { smtc_.IsRewindEnabled(v); });

    const double rate = info.rate > 0.0 ? info.rate : 1.0;
    SetIfChanged(applied_.rate, rate,
                 [&](double v) { smtc_.PlaybackRate(v); });

    if (applied_.has_metadata) {
      PublishTimeline(info.duration_ms, info.position_ms,
                      info.status == PlaybackStatus::kPlaying, rate, false);
    }
  });
}

std::optional<std::string> SmtcSession::Clear() {
  ++art_generation_;
  if (!smtc_) return std::nullopt;
  auto error = Guarded("clear", [&] {
    smtc_.PlaybackStatus(wm::MediaPlaybackStatus::Stopped);
    smtc_.IsEnabled(false);
    updater_.ClearAll();
    updater_.Update();
  });
  // Everything was reset; the next calls must reapply it all.
  applied_ = AppliedState{};
  return error;
}

int64_t SmtcSession::ExpectedPositionMs(
    std::chrono::steady_clock::time_point now) const {
  if (!applied_.has_timeline) return 0;
  int64_t position = applied_.position_ms;
  if (applied_.advancing) {
    const auto elapsed = std::chrono::duration_cast<std::chrono::milliseconds>(
                             now - applied_.published_at)
                             .count();
    position += static_cast<int64_t>(static_cast<double>(elapsed) *
                                     applied_.timeline_rate);
  }
  if (applied_.duration_ms > 0) {
    position = (std::min)(position, applied_.duration_ms);
  }
  return (std::max)(position, int64_t{0});
}

void SmtcSession::PublishTimeline(int64_t duration_ms, int64_t position_ms,
                                  bool advancing, double rate, bool force) {
  const auto now = std::chrono::steady_clock::now();
  duration_ms = (std::max)(duration_ms, int64_t{0});
  position_ms = (std::max)(position_ms, int64_t{0});
  if (duration_ms > 0) position_ms = (std::min)(position_ms, duration_ms);

  const bool changed =
      force || !applied_.has_timeline || duration_ms != applied_.duration_ms ||
      advancing != applied_.advancing || rate != applied_.timeline_rate ||
      std::llabs(position_ms - ExpectedPositionMs(now)) >
          kTimelineDriftToleranceMs;
  if (!changed) return;

  wm::SystemMediaTransportControlsTimelineProperties props;
  props.StartTime(MsToTimeSpan(0));
  props.MinSeekTime(MsToTimeSpan(0));
  props.EndTime(MsToTimeSpan(duration_ms));
  props.MaxSeekTime(MsToTimeSpan(duration_ms));
  props.Position(MsToTimeSpan(position_ms));
  smtc_.UpdateTimelineProperties(props);  // Throws to the caller's guard.

  applied_.has_timeline = true;
  applied_.duration_ms = duration_ms;
  applied_.position_ms = position_ms;
  applied_.advancing = advancing;
  applied_.timeline_rate = rate;
  applied_.published_at = now;
}

void SmtcSession::LoadLocalArtwork(const std::wstring& path,
                                   uint64_t generation) {
  // Resolving a StorageFile is async; never wait for it here. Completion runs
  // on a thread-pool thread and hands the (agile) result to the platform
  // thread, where it is applied only if the track is still current.
  Guarded("load artwork file", [&] {
    auto operation = ws::StorageFile::GetFileFromPathAsync(path);
    operation.Completed(
        [dispatcher = dispatcher_, weak = weak_from_this(), generation](
            const wf::IAsyncOperation<ws::StorageFile>& op,
            wf::AsyncStatus status) {
          if (status != wf::AsyncStatus::Completed) return;
          try {
            auto artwork =
                wss::RandomAccessStreamReference::CreateFromFile(op.GetResults());
            dispatcher->Post([weak, generation, artwork] {
              if (auto self = weak.lock()) {
                self->ApplyArtwork(generation, artwork);
              }
            });
          } catch (...) {
            // Missing/unreadable file: the track simply has no artwork.
          }
        });
  });
}

void SmtcSession::ApplyArtwork(
    uint64_t generation, const wss::RandomAccessStreamReference& artwork) {
  if (generation != art_generation_ || !updater_ || !applied_.has_metadata) {
    return;  // Track changed meanwhile.
  }
  Guarded("set artwork", [&] {
    updater_.Thumbnail(artwork);
    updater_.Update();
  });
}

}  // namespace audio_service_win
