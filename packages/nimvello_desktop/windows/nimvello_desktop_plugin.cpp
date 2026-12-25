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

// Replaces the marker before returning, because the system can end the process
// as soon as WM_ENDSESSION returns. The temporary file has its own name, so it
// cannot collide with a write from Dart.
void WriteMarker(const std::wstring& path, const std::string& marker) {
  const std::wstring temporary = path + L".end.tmp";
  const HANDLE file =
      ::CreateFileW(temporary.c_str(), GENERIC_WRITE, 0, nullptr, CREATE_ALWAYS,
                    FILE_ATTRIBUTE_NORMAL, nullptr);
  if (file == INVALID_HANDLE_VALUE) return;
  const DWORD size = static_cast<DWORD>(marker.size());
  DWORD written = 0;
  const bool complete =
      ::WriteFile(file, marker.data(), size, &written, nullptr) != 0 &&
      written == size && ::FlushFileBuffers(file) != 0;
  ::CloseHandle(file);
  if (!complete) return;
  // Retried, because a write from Dart or a scanner can hold the file briefly.
  for (int attempt = 0; attempt < 5; ++attempt) {
    if (::MoveFileExW(temporary.c_str(), path.c_str(),
                      MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH)) {
      return;
    }
    ::Sleep(20);
  }
}

const std::string* Text(const flutter::EncodableMap& map, const char* key) {
  const auto found = map.find(Value(key));
  return found == map.end() ? nullptr : std::get_if<std::string>(&found->second);
}

class NimvelloDesktopPlugin : public flutter::Plugin {
 public:
  explicit NimvelloDesktopPlugin(flutter::PluginRegistrarWindows* registrar)
      : registrar_(registrar),
        channel_(registrar->messenger(), "nimvello_desktop/windows",
                 &flutter::StandardMethodCodec::GetInstance()),
        power_channel_(registrar->messenger(), "nimvello_desktop/windows/power",
                       &flutter::StandardMethodCodec::GetInstance()),
        session_channel_(registrar->messenger(),
                         "nimvello_desktop/windows/session",
                         &flutter::StandardMethodCodec::GetInstance()),
        close_channel_(registrar->messenger(), "nimvello_desktop/windows/close",
                       &flutter::StandardMethodCodec::GetInstance()) {
    channel_.SetMethodCallHandler(
        [this](const flutter::MethodCall<Value>& call,
               std::unique_ptr<Result> result) { Handle(call, *result); });
    window_proc_id_ = registrar_->RegisterTopLevelWindowProcDelegate(
        [this](HWND, UINT message, WPARAM wparam,
               LPARAM lparam) -> std::optional<LRESULT> {
          if (message == WM_POWERBROADCAST) ReportPower(wparam);
          // Not WM_QUERYENDSESSION: another app can still cancel then.
          if (message == WM_ENDSESSION && wparam != 0) EndSession(lparam);
          // A WM_CLOSE that reaches this point destroys the window, and the
          // engine with it, before Dart could save anything. So Dart closes
          // the window itself when it is done. A session end is not a
          // WM_CLOSE, so it is never held.
          if (message == WM_CLOSE && hold_close_) {
            // Once, so a second close still ends an app that does not answer.
            hold_close_ = false;
            close_channel_.InvokeMethod("closeRequested", nullptr);
            return 0;
          }
          // Otherwise never handled here, so that other plugins still see the
          // message.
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

  void EndSession(LPARAM reason) {
    // Restart Manager closes the app for an installer or a Store update. The
    // system is not shutting down then.
    const bool closing_app = (reason & ENDSESSION_CLOSEAPP) != 0;
    if (!marker_path_.empty()) {
      WriteMarker(marker_path_,
                  closing_app ? close_app_marker_ : shutdown_marker_);
    }
    session_channel_.InvokeMethod(
        "sessionEnding", std::make_unique<Value>(
                             closing_app ? "updateRestart" : "systemShutdown"));
  }

  // Keeps what to write when the session ends. Dart decides the bytes.
  void ArmSessionEnd(const flutter::MethodCall<Value>& call, Result& result) {
    const auto* map = std::get_if<flutter::EncodableMap>(call.arguments());
    if (map == nullptr) return result.Error("bad_arguments");
    const std::string* path = Text(*map, "path");
    const std::string* shutdown = Text(*map, "shutdownMarker");
    const std::string* close_app = Text(*map, "closeAppMarker");
    if (path == nullptr || shutdown == nullptr || close_app == nullptr) {
      return result.Error("bad_arguments");
    }
    marker_path_ = ToUtf16(*path);
    shutdown_marker_ = *shutdown;
    close_app_marker_ = *close_app;
    result.Success();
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
    } else if (method == "holdClose") {
      const auto* hold = std::get_if<bool>(call.arguments());
      if (hold == nullptr) return result.Error("bad_arguments");
      hold_close_ = *hold;
      result.Success();
    } else if (method == "armSessionEnd") {
      ArmSessionEnd(call, result);
    } else if (method == "disarmSessionEnd") {
      marker_path_.clear();
      result.Success();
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
  flutter::MethodChannel<Value> session_channel_;
  flutter::MethodChannel<Value> close_channel_;
  bool hold_close_ = false;
  std::wstring marker_path_;
  std::string shutdown_marker_;
  std::string close_app_marker_;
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
