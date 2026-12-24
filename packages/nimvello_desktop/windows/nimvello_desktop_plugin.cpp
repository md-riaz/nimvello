#include "include/nimvello_desktop/nimvello_desktop_plugin_c_api.h"

#include <windows.h>

#include <flutter/method_channel.h>
#include <flutter/plugin_registrar_windows.h>
#include <flutter/standard_method_codec.h>

#include <memory>
#include <optional>
#include <string>
#include <utility>
#include <variant>
#include <vector>

#include "startup_internal.h"

namespace nimvello_desktop {
namespace {

using Value = flutter::EncodableValue;
using Result = flutter::MethodResult<Value>;

std::wstring ToUtf16(const std::string& text) {
  if (text.empty()) return L"";
  const int size = static_cast<int>(text.size());
  const int length =
      ::MultiByteToWideChar(CP_UTF8, 0, text.data(), size, nullptr, 0);
  std::wstring wide(length, L'\0');
  ::MultiByteToWideChar(CP_UTF8, 0, text.data(), size, wide.data(), length);
  return wide;
}

// Replaces what is not valid UTF-16, because Dart rejects malformed UTF-8.
std::string ToUtf8(const std::wstring& text) {
  if (text.empty()) return "";
  const int size = static_cast<int>(text.size());
  const int length = ::WideCharToMultiByte(CP_UTF8, 0, text.data(), size,
                                           nullptr, 0, nullptr, nullptr);
  std::string narrow(length, '\0');
  ::WideCharToMultiByte(CP_UTF8, 0, text.data(), size, narrow.data(), length,
                        nullptr, nullptr);
  return narrow;
}

class NimvelloDesktopPlugin : public flutter::Plugin {
 public:
  explicit NimvelloDesktopPlugin(flutter::PluginRegistrarWindows* registrar)
      : registrar_(registrar),
        channel_(registrar->messenger(), "nimvello_desktop/windows",
                 &flutter::StandardMethodCodec::GetInstance()),
        power_channel_(registrar->messenger(), "nimvello_desktop/windows/power",
                       &flutter::StandardMethodCodec::GetInstance()) {
    channel_.SetMethodCallHandler(
        [this](const flutter::MethodCall<Value>& call,
               std::unique_ptr<Result> result) { Handle(call, *result); });
    window_proc_id_ = registrar_->RegisterTopLevelWindowProcDelegate(
        [this](HWND, UINT message, WPARAM wparam,
               LPARAM) -> std::optional<LRESULT> {
          if (message == WM_POWERBROADCAST) ReportPower(wparam);
          // Never handled here, so that other plugins still see the message.
          return std::nullopt;
        });
  }

  // Runs while the engine is being destroyed, when the messenger has no engine
  // any more. So the channel handler stays registered: unregistering it here
  // crashes the app at exit.
  ~NimvelloDesktopPlugin() override {
    registrar_->UnregisterTopLevelWindowProcDelegate(window_proc_id_);
    ReleaseInstanceHandler(this);
  }

 private:
  void ReportPower(WPARAM event) {
    const char* method = nullptr;
    if (event == PBT_APMSUSPEND) {
      method = "suspending";
    } else if (event == PBT_APMRESUMESUSPEND ||
               event == PBT_APMRESUMEAUTOMATIC) {
      method = "resumed";
    }
    if (method != nullptr) power_channel_.InvokeMethod(method, nullptr);
  }

  void Handle(const flutter::MethodCall<Value>& call, Result& result) {
    const std::string& method = call.method_name();
    if (method == "claimInstance") {
      const auto* app_id = std::get_if<std::string>(call.arguments());
      if (app_id == nullptr) return result.Error("bad_arguments");
      const bool claimed = ClaimInstance(
          ToUtf16(*app_id), this,
          [this](const std::vector<std::wstring>& launch) {
            flutter::EncodableList arguments;
            for (const std::wstring& argument : launch) {
              arguments.emplace_back(ToUtf8(argument));
            }
            channel_.InvokeMethod("onSecondaryLaunch",
                                  std::make_unique<Value>(arguments));
          });
      result.Success(Value(claimed));
    } else if (method == "watchPower") {
      // The window messages are already forwarded. This tells Dart that the
      // plugin is here.
      result.Success(Value(true));
    } else if (method == "mainWindow") {
      result.Success(Value(MainWindow()));
    } else if (method == "setStartHidden") {
      const auto* hidden = std::get_if<bool>(call.arguments());
      if (hidden == nullptr) return result.Error("bad_arguments");
      SetStartHidden(*hidden);
      result.Success();
    } else if (method == "isHidden") {
      result.Success(Value(StartsHidden()));
    } else if (method == "setStage") {
      const auto* stage = std::get_if<int32_t>(call.arguments());
      if (stage == nullptr) return result.Error("bad_arguments");
      SetStage(*stage);
      result.Success();
    } else if (method == "reportFailure") {
      ReportFailure();
      result.Success();
    } else {
      result.NotImplemented();
    }
  }

  // The runner's window that holds this engine's view, or zero without one.
  int64_t MainWindow() const {
    flutter::FlutterView* view = registrar_->GetView();
    if (view == nullptr) return 0;
    return static_cast<int64_t>(reinterpret_cast<intptr_t>(
        ::GetAncestor(view->GetNativeWindow(), GA_ROOT)));
  }

  flutter::PluginRegistrarWindows* registrar_;
  flutter::MethodChannel<Value> channel_;
  flutter::MethodChannel<Value> power_channel_;
  int window_proc_id_ = 0;
};

}  // namespace
}  // namespace nimvello_desktop

void NimvelloDesktopPluginCApiRegisterWithRegistrar(
    FlutterDesktopPluginRegistrarRef registrar) {
  auto* windows_registrar =
      flutter::PluginRegistrarManager::GetInstance()
          ->GetRegistrar<flutter::PluginRegistrarWindows>(registrar);
  windows_registrar->AddPlugin(
      std::make_unique<nimvello_desktop::NimvelloDesktopPlugin>(
          windows_registrar));
}
