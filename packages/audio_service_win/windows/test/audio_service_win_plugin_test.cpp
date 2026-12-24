#include <gtest/gtest.h>
#include <windows.h>

#include "smtc_session.h"

namespace audio_service_win {
namespace test {

MediaMetadata Track() {
  MediaMetadata m;
  m.id = L"1";
  m.title = L"Title";
  m.artist = L"Artist";
  m.album = L"Album";
  m.art_url = L"https://example.com/a.jpg";
  return m;
}

TEST(MediaMetadata, ArtworkFileArrivingLaterIsTheSameItem) {
  MediaMetadata later = Track();
  later.art_path = L"C:\\cache\\a.jpg";
  EXPECT_TRUE(Track().SameItem(later));
}

TEST(MediaMetadata, DifferentTrackIsANewItem) {
  MediaMetadata other = Track();
  other.id = L"2";
  EXPECT_FALSE(Track().SameItem(other));
  other = Track();
  other.title = L"Other";
  EXPECT_FALSE(Track().SameItem(other));
}

}  // namespace test
}  // namespace audio_service_win
