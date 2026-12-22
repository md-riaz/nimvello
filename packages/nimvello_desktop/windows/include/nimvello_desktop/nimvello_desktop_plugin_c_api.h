#ifndef NIMVELLO_DESKTOP_PLUGIN_C_API_H_
#define NIMVELLO_DESKTOP_PLUGIN_C_API_H_

#include <flutter_plugin_registrar.h>

#ifdef FLUTTER_PLUGIN_IMPL
#define NIMVELLO_DESKTOP_PLUGIN_EXPORT __declspec(dllexport)
#else
#define NIMVELLO_DESKTOP_PLUGIN_EXPORT __declspec(dllimport)
#endif

#ifdef __cplusplus
extern "C" {
#endif

NIMVELLO_DESKTOP_PLUGIN_EXPORT void
NimvelloDesktopPluginCApiRegisterWithRegistrar(
    FlutterDesktopPluginRegistrarRef registrar);

#ifdef __cplusplus
}
#endif

#endif  // NIMVELLO_DESKTOP_PLUGIN_C_API_H_
