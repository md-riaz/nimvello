#ifndef NIMVELLO_DESKTOP_STARTUP_INTERNAL_H_
#define NIMVELLO_DESKTOP_STARTUP_INTERNAL_H_

#include <functional>
#include <string>
#include <vector>

#include "include/nimvello_desktop/startup.h"

// What the method channel needs from the startup code. Call these on the main
// thread only.
namespace nimvello_desktop {

using LaunchHandler =
    std::function<void(const std::vector<std::wstring>& arguments)>;

// Connects Dart to an instance that NimvelloStartupBegin already owns. Returns
// false when the runner does not use it, or uses it with another app ID, so
// that Dart can fall back to claiming the instance itself.
//
// |owner| identifies the caller for ReleaseInstanceHandler.
//
// Launches that arrived earlier are delivered once |handler| is set and the
// first frame is drawn. Waiting for the frame keeps Dart from showing a window
// that has nothing in it yet.
bool ClaimInstance(const std::wstring& app_id, const void* owner,
                   LaunchHandler handler);

// Forgets the handler if it is still the one of |owner|. Later launches are
// kept until there is a new one.
void ReleaseInstanceHandler(const void* owner);

// Replaces the start_hidden option. While it is set, no window shows until the
// user launches the app again. A launch at login stays hidden either way.
void SetStartHidden(bool hidden);

// Whether the main window stays hidden at the first frame, as things stand.
bool StartsHidden();

// Shows the text for a value of the Dart enum StartupStage.
void SetStage(int stage);

// Shows the failure text with Retry and Exit.
void ReportFailure();

}  // namespace nimvello_desktop

#endif  // NIMVELLO_DESKTOP_STARTUP_INTERNAL_H_
