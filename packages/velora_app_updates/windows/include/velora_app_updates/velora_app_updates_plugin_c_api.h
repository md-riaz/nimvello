#ifndef FLUTTER_PLUGIN_VELORA_APP_UPDATES_PLUGIN_C_API_H_
#define FLUTTER_PLUGIN_VELORA_APP_UPDATES_PLUGIN_C_API_H_

#include <flutter_plugin_registrar.h>

#ifdef FLUTTER_PLUGIN_IMPL
#define VELORA_APP_UPDATES_EXPORT __declspec(dllexport)
#else
#define VELORA_APP_UPDATES_EXPORT __declspec(dllimport)
#endif

#ifdef __cplusplus
extern "C" {
#endif

VELORA_APP_UPDATES_EXPORT void VeloraAppUpdatesPluginCApiRegisterWithRegistrar(
    FlutterDesktopPluginRegistrarRef registrar);

#ifdef __cplusplus
}
#endif

#endif
