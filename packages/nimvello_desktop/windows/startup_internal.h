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
// Launches that arrived earlier are delivered once |handler| is set and the
// first frame is drawn. Waiting for the frame keeps Dart from showing a window
// that has nothing in it yet.
bool ClaimInstance(const std::wstring& app_id, LaunchHandler handler);

// Forgets the handler. Later launches are kept until there is a new one.
void ReleaseInstanceHandler();

// Keeps the main window hidden at the first frame, unless the user launched the
// app again in the meantime.
void KeepHidden();

// Whether the main window stays hidden at the first frame, as things stand.
bool StartsHidden();

// Shows the text for a value of the Dart enum StartupStage.
void SetStage(int stage);

// Shows the failure text with Retry and Exit.
void ReportFailure();

}  // namespace nimvello_desktop

#endif  // NIMVELLO_DESKTOP_STARTUP_INTERNAL_H_
