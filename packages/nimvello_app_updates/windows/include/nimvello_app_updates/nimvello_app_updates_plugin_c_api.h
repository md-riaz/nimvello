#ifndef FLUTTER_PLUGIN_NIMVELLO_APP_UPDATES_PLUGIN_C_API_H_
#define FLUTTER_PLUGIN_NIMVELLO_APP_UPDATES_PLUGIN_C_API_H_

#include <flutter_plugin_registrar.h>

#ifdef FLUTTER_PLUGIN_IMPL
#define NIMVELLO_APP_UPDATES_EXPORT __declspec(dllexport)
#else
#define NIMVELLO_APP_UPDATES_EXPORT __declspec(dllimport)
#endif

#ifdef __cplusplus
extern "C" {
#endif

NIMVELLO_APP_UPDATES_EXPORT void NimvelloAppUpdatesPluginCApiRegisterWithRegistrar(
    FlutterDesktopPluginRegistrarRef registrar);

#ifdef __cplusplus
}
#endif

#endif
