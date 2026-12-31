#include <winrt/Windows.ApplicationModel.h>
#include <winrt/Windows.Foundation.Collections.h>
#include <winrt/Windows.Services.Store.h>

#include <chrono>

// Called only from a Dart worker isolate. This queries availability only.
// The Store owns the download, consent UI and installation.
namespace {
bool HasAppUpdate() {
  using namespace winrt::Windows;
  const auto family = ApplicationModel::Package::Current().Id().FamilyName();
  const auto context = Services::Store::StoreContext::GetDefault();
  auto query = context.GetAppAndOptionalStorePackageUpdatesAsync();
  if (query.wait_for(std::chrono::seconds(15)) !=
      Foundation::AsyncStatus::Completed) {
    query.Cancel();
    return false;
  }
  for (const auto& update : query.GetResults()) {
    // Optional packages can be updated independently of Bloomee.
    if (update.Package().Id().FamilyName() == family) return true;
  }
  return false;
}
}  // namespace

extern "C" __declspec(dllexport) int BloomeeHasStoreUpdate() noexcept {
  try {
    winrt::init_apartment(winrt::apartment_type::multi_threaded);
  } catch (...) {
    return -1;
  }
  int result = -1;
  try {
    result = HasAppUpdate() ? 1 : 0;
  } catch (...) {
    // Store unavailable, offline, or no matching Store entitlement.
  }
  winrt::uninit_apartment();
  return result;
}
