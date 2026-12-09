/// Identity metadata for the active foreground window / application.
final class ForegroundTarget {
  const ForegroundTarget({
    this.processId,
    this.windowHandle,
    this.appName,
    this.bundleId,
    this.processPath,
    this.windowTitle,
    this.windowClass,
    this.isCurrentApp = false,
  });

  /// OS process identifier owning the foreground window or application.
  final int? processId;

  /// Native window handle (e.g. Win32 `HWND` address), when available.
  final int? windowHandle;

  /// Human-readable application name or executable name.
  final String? appName;

  /// Platform bundle identifier (e.g. macOS `CFBundleIdentifier`), when
  /// available.
  final String? bundleId;

  /// Full executable or bundle path on disk, when available.
  final String? processPath;

  /// Title of the active window, when available.
  final String? windowTitle;

  /// Native window class name (e.g. Win32 class name), when available.
  final String? windowClass;

  /// Whether the foreground window / application belongs to this process.
  final bool isCurrentApp;

  @override
  bool operator ==(Object other) =>
      other is ForegroundTarget &&
      other.processId == processId &&
      other.windowHandle == windowHandle &&
      other.appName == appName &&
      other.bundleId == bundleId &&
      other.processPath == processPath &&
      other.windowTitle == windowTitle &&
      other.windowClass == windowClass &&
      other.isCurrentApp == isCurrentApp;

  @override
  int get hashCode => Object.hash(
    processId,
    windowHandle,
    appName,
    bundleId,
    processPath,
    windowTitle,
    windowClass,
    isCurrentApp,
  );

  @override
  String toString() =>
      'ForegroundTarget(processId: $processId, '
      'windowHandle: $windowHandle, appName: $appName, '
      'bundleId: $bundleId, processPath: $processPath, '
      'windowTitle: $windowTitle, windowClass: $windowClass, '
      'isCurrentApp: $isCurrentApp)';
}

/// Inspects the current foreground application / window.
abstract interface class ForegroundAppPort {
  /// Returns `true` when this process owns the foreground window or active
  /// application.
  Future<bool> isAppForeground();

  /// Captures metadata for the current foreground window / application, or
  /// `null` when unavailable.
  Future<ForegroundTarget?> captureTarget();
}
