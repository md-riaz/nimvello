#include <windows.h>
#include <appmodel.h>
#include <shobjidl_core.h>

#include <atomic>
#include <exception>
#include <memory>
#include <optional>
#include <string>
#include <utility>

#include "include/nimvello_app_updates/nimvello_app_updates_plugin_c_api.h"

#include <flutter/method_channel.h>
#include <flutter/plugin_registrar_windows.h>
#include <flutter/standard_method_codec.h>
#include <winrt/Windows.ApplicationModel.h>
#include <winrt/Windows.Foundation.h>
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

// Shared by the plugin, the running Store operation and its progress handler,
// so none of them can outlive what it touches.
struct StoreState {
  // Platform thread only. Null once the plugin is destroyed.
  flutter::MethodChannel<Value>* channel = nullptr;
  // Platform thread only. The running operation, empty when idle.
  std::string operation;
  // Written by the Store's progress thread.
  std::atomic<HWND> window{nullptr};
  std::atomic<double> progress{0.0};
  std::atomic<bool> deploying{false};
};

// Clears the running operation when the coroutine ends.
struct OperationGuard {
  std::shared_ptr<StoreState> state;
  bool owns;
  ~OperationGuard() {
    if (owns) {
      state->operation.clear();
    }
  }
};

UINT ProgressMessage() {
  static const UINT message =
      RegisterWindowMessageW(L"dev.nimvello.app_updates.progress");
  return message;
}

// Sends the latest progress to Dart. Platform thread only.
void SendProgress(const StoreState& state) {
  if (state.channel == nullptr ||
      (state.operation != "download" && state.operation != "install")) {
    return;
  }
  state.channel->InvokeMethod(
      "state", std::make_unique<Value>(flutter::EncodableMap{
                   {Value("operation"), Value(state.operation)},
                   {Value("progress"), Value(state.progress.load())},
                   {Value("deploying"), Value(state.deploying.load())},
               }));
}

void ReportCheck(Result& result, const char* status, bool can_update = false,
                 const std::string& package = std::string()) {
  flutter::EncodableMap data{
      {Value("status"), Value(status)},
      {Value("canUpdateInApp"), Value(can_update)},
  };
  if (!package.empty()) {
    data[Value("package")] = Value(package);
  }
  result.Success(Value(data));
}

// download and install reply with a map, update with a string.
void ReportOutcome(Result& result, const std::string& method,
                   const char* outcome,
                   const std::string& package = std::string()) {
  if (method == "update") {
    result.Success(Value(outcome));
    return;
  }
  flutter::EncodableMap data{{Value("outcome"), Value(outcome)}};
  if (!package.empty()) {
    data[Value("package")] = Value(package);
  }
  result.Success(Value(data));
}

winrt::fire_and_forget RunStoreOperation(std::shared_ptr<StoreState> state,
                                         HWND window, std::string method,
                                         std::unique_ptr<Result> result) {
  const bool check = method == "check";
  // Only one request that downloads or installs may run at a time.
  if (!check && !state->operation.empty()) {
    result->Error("store_busy", "A Microsoft Store request is already running.");
    co_return;
  }
  const OperationGuard guard{state, !check};
  if (!check) {
    state->operation = method;
    state->progress = 0.0;
    state->deploying = false;
    state->window = window;
  }
  try {
    UINT32 package_name_length = 0;
    if (GetCurrentPackageFullName(&package_name_length, nullptr) ==
            APPMODEL_ERROR_NO_PACKAGE ||
        Package::Current().SignatureKind() != PackageSignatureKind::Store) {
      if (check) {
        ReportCheck(*result, "unsupported");
      } else {
        ReportOutcome(*result, method, "unsupported");
      }
      co_return;
    }

    const auto family = Package::Current().Id().FamilyName();
    const auto full_name =
        winrt::to_string(Package::Current().Id().FullName());
    if (window == nullptr) {
      result->Error("store_window_unavailable");
      co_return;
    }
    const auto store = StoreContext::GetDefault();
    winrt::check_hresult(store.as<IInitializeWithWindow>()->Initialize(window));
    const auto updates = co_await store.GetAppAndOptionalStorePackageUpdatesAsync();
    // The engine may have shut down while the Store was answering.
    if (state->channel == nullptr) {
      co_return;
    }
    auto app_updates = winrt::single_threaded_vector<StorePackageUpdate>();
    for (const auto& update : updates) {
      if (update.Package().Id().FamilyName() == family) {
        app_updates.Append(update);
      }
    }
    if (check) {
      const bool available = app_updates.Size() != 0;
      ReportCheck(*result, available ? "available" : "upToDate", available,
                  full_name);
      co_return;
    }
    if (app_updates.Size() == 0) {
      // update keeps its earlier reply.
      ReportOutcome(*result, method,
                    method == "update" ? "unsupported" : "upToDate");
      co_return;
    }
    auto operation =
        method == "download"
            ? store.RequestDownloadStorePackageUpdatesAsync(app_updates)
            : store.RequestDownloadAndInstallStorePackageUpdatesAsync(
                  app_updates);
    if (method != "update") {
      // Runs on any thread, so it only stores values and wakes the window.
      operation.Progress([state](const auto&, const auto& status) {
        state->progress = status.TotalDownloadProgress;
        if (status.PackageUpdateState == StorePackageUpdateState::Deploying) {
          state->deploying = true;
        }
        const HWND target = state->window.load();
        if (target != nullptr) {
          PostMessageW(target, ProgressMessage(), 0, 0);
        }
      });
    }
    const auto outcome = co_await operation;
    if (state->channel == nullptr) {
      co_return;
    }
    switch (outcome.OverallState()) {
      case StorePackageUpdateState::Completed:
        if (method == "download") {
          ReportOutcome(*result, method, "downloaded", full_name);
        } else {
          ReportOutcome(*result, method, "installationRequested");
        }
        break;
      case StorePackageUpdateState::Canceled:
        ReportOutcome(*result, method, "cancelled");
        break;
      default:
        result->Error("store_update_failed",
                      "The Microsoft Store could not complete the update.");
    }
  } catch (const winrt::hresult_error& error) {
    if (state->channel != nullptr) {
      result->Error("store_operation_failed", winrt::to_string(error.message()));
    }
  } catch (const std::exception& error) {
    if (state->channel != nullptr) {
      result->Error("store_operation_failed", error.what());
    }
  }
}

class NimvelloAppUpdatesPlugin : public flutter::Plugin {
 public:
  explicit NimvelloAppUpdatesPlugin(flutter::PluginRegistrarWindows* registrar)
      : registrar_(registrar),
        channel_(registrar->messenger(), "dev.nimvello/app_updates",
                 &flutter::StandardMethodCodec::GetInstance()),
        state_(std::make_shared<StoreState>()) {
    state_->channel = &channel_;
    window_proc_id_ = registrar_->RegisterTopLevelWindowProcDelegate(
        [state = state_](HWND, UINT message, WPARAM,
                         LPARAM) -> std::optional<LRESULT> {
          if (message == ProgressMessage()) {
            SendProgress(*state);
          }
          return std::nullopt;
        });
    channel_.SetMethodCallHandler(
        [registrar, state = state_](const flutter::MethodCall<Value>& call,
                                    std::unique_ptr<Result> result) {
          const std::string& method = call.method_name();
          if (method != "check" && method != "update" &&
              method != "download" && method != "install") {
            result->NotImplemented();
            return;
          }
          auto* view = registrar->GetView();
          HWND window = view ? GetAncestor(view->GetNativeWindow(), GA_ROOT) : nullptr;
          RunStoreOperation(state, window, method, std::move(result));
        });
  }

  // The channel handler stays registered: the engine is already gone when this
  // runs at shutdown, and unregistering would crash.
  ~NimvelloAppUpdatesPlugin() override {
    state_->channel = nullptr;
    state_->window = nullptr;
    registrar_->UnregisterTopLevelWindowProcDelegate(window_proc_id_);
  }

 private:
  flutter::PluginRegistrarWindows* registrar_;
  flutter::MethodChannel<Value> channel_;
  std::shared_ptr<StoreState> state_;
  int window_proc_id_ = 0;
};
}  // namespace

void NimvelloAppUpdatesPluginCApiRegisterWithRegistrar(
    FlutterDesktopPluginRegistrarRef registrar) {
  auto* windows_registrar =
      flutter::PluginRegistrarManager::GetInstance()
          ->GetRegistrar<flutter::PluginRegistrarWindows>(registrar);
  windows_registrar->AddPlugin(
      std::make_unique<NimvelloAppUpdatesPlugin>(windows_registrar));
}
