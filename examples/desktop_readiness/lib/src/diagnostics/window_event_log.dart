import 'dart:io';

import 'package:nativeapi/nativeapi.dart';

/// Appends `maximized` and `restored` to the file at [path] when nativeapi
/// reports them, so that `tool/windows_startup_smoke.py` can check that window
/// events still arrive after the native startup window.
void logWindowEvents(String path) {
  final file = File(path);
  void log(String event) =>
      file.writeAsStringSync('$event\n', mode: FileMode.append, flush: true);

  WindowManager.instance.addListener((event) {
    if (event is WindowMaximizedEvent) log('maximized');
    if (event is WindowRestoredEvent) log('restored');
  });
}
