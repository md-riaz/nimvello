#include <windows.h>
#include <appmodel.h>
#include <shobjidl_core.h>

#include <exception>
#include <memory>
#include <utility>

#include "include/velora_app_updates/velora_app_updates_plugin_c_api.h"

#include <flutter/method_channel.h>
#include <flutter/plugin_registrar_windows.h>
#include <flutter/standard_method_codec.h>
#include <winrt/Windows.ApplicationModel.h>
#include <winrt/Windows.Foundation.Collections.h>
#include <winrt/Windows.Services.Store.h>

namespace {
using Value = flutter::EncodableValue;
using Result = flutter::MethodResult<Value>;
using winrt::Windows::ApplicationModel::Package;
using winrt::Windows::ApplicationModel::PackageSignatureKind;
using winrt::Windows::Services::Store::StoreContext;
using winrt::Windows::Services::Store::StorePackageUpdate;
using winrt::Windows::Services::Store::StorePackageUpdateState;

void ReportCheck(Result& result, const char* status, bool can_update = false) {
  result.Success(Value(flutter::EncodableMap{
      {Value("status"), Value(status)},
      {Value("canUpdateInApp"), Value(can_update)},
  }));
}

winrt::fire_and_forget RunStoreOperation(HWND window, bool install,
                                        std::unique_ptr<Result> result) {
  try {
    UINT32 package_name_length = 0;
    if (GetCurrentPackageFullName(&package_name_length, nullptr) ==
            APPMODEL_ERROR_NO_PACKAGE ||
        Package::Current().SignatureKind() != PackageSignatureKind::Store) {
      if (install) {
        result->Success(Value("unsupported"));
      } else {
        ReportCheck(*result, "unsupported");
      }
      co_return;
    }

    const auto family = Package::Current().Id().FamilyName();
    const auto store = StoreContext::GetDefault();
    if (install) {
      if (window == nullptr) {
        result->Error("store_window_unavailable");
        co_return;
      }
      winrt::check_hresult(store.as<IInitializeWithWindow>()->Initialize(window));
    }
    const auto updates = co_await store.GetAppAndOptionalStorePackageUpdatesAsync();
    auto app_updates = winrt::single_threaded_vector<StorePackageUpdate>();
    for (const auto& update : updates) {
      if (update.Package().Id().FamilyName() == family) {
        app_updates.Append(update);
      }
    }
    if (!install) {
      const bool available = app_updates.Size() != 0;
      ReportCheck(*result, available ? "available" : "upToDate", available);
      co_return;
    }
    if (app_updates.Size() == 0) {
      result->Success(Value("unsupported"));
      co_return;
    }
    const auto outcome =
        co_await store.RequestDownloadAndInstallStorePackageUpdatesAsync(app_updates);
    switch (outcome.OverallState()) {
      case StorePackageUpdateState::Completed:
        result->Success(Value("installationRequested"));
        break;
      case StorePackageUpdateState::Canceled:
        result->Success(Value("cancelled"));
        break;
      default:
        result->Error("store_update_failed", "The Microsoft Store could not install the update.");
    }
  } catch (const winrt::hresult_error& error) {
    result->Error("store_operation_failed", winrt::to_string(error.message()));
  } catch (const std::exception& error) {
    result->Error("store_operation_failed", error.what());
  }
}

class VeloraAppUpdatesPlugin : public flutter::Plugin {
 public:
  explicit VeloraAppUpdatesPlugin(flutter::PluginRegistrarWindows* registrar)
      : channel_(registrar->messenger(), "dev.velora/app_updates",
                 &flutter::StandardMethodCodec::GetInstance()) {
    channel_.SetMethodCallHandler(
        [registrar](const flutter::MethodCall<Value>& call,
                    std::unique_ptr<Result> result) {
          if (call.method_name() != "check" && call.method_name() != "update") {
            result->NotImplemented();
            return;
          }
          auto* view = registrar->GetView();
          HWND window = view ? GetAncestor(view->GetNativeWindow(), GA_ROOT) : nullptr;
          RunStoreOperation(window, call.method_name() == "update", std::move(result));
        });
  }

  ~VeloraAppUpdatesPlugin() override { channel_.SetMethodCallHandler(nullptr); }

 private:
  flutter::MethodChannel<Value> channel_;
};
}  // namespace

void VeloraAppUpdatesPluginCApiRegisterWithRegistrar(
    FlutterDesktopPluginRegistrarRef registrar) {
  auto* windows_registrar =
      flutter::PluginRegistrarManager::GetInstance()
          ->GetRegistrar<flutter::PluginRegistrarWindows>(registrar);
  windows_registrar->AddPlugin(
      std::make_unique<VeloraAppUpdatesPlugin>(windows_registrar));
}
