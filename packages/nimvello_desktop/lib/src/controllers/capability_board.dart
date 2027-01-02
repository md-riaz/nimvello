import '../service.dart';
import 'contracts.dart';

/// Holds the published [DesktopCapabilities]. The startup phases publish whole
/// snapshots; at runtime each owner pushes the value that changed.
final class CapabilityBoard implements CapabilityReporter {
  DesktopCapabilities _capabilities = const DesktopCapabilities();

  @override
  DesktopCapabilities get capabilities => _capabilities;

  void publish(DesktopCapabilities capabilities) =>
      _capabilities = capabilities;

  @override
  void setProblem(String name, String? problem) {
    final problems = Map.of(_capabilities.problems);
    if (problem == null) {
      problems.remove(name);
    } else {
      problems[name] = problem;
    }
    _update(problems: Map.unmodifiable(problems));
  }

  @override
  void setCaptionMode(TitleBarCaptionMode mode) =>
      _update(titleBarCaptionMode: mode);

  @override
  void setHotkeys({
    required bool available,
    required Map<String, String> conflicts,
  }) => _update(
    hotkeysAvailable: available,
    hotkeyConflicts: Map.unmodifiable(conflicts),
  );

  void _update({
    bool? hotkeysAvailable,
    TitleBarCaptionMode? titleBarCaptionMode,
    Map<String, String>? problems,
    Map<String, String>? hotkeyConflicts,
  }) {
    final current = _capabilities;
    _capabilities = DesktopCapabilities(
      window: current.window,
      tray: current.tray,
      autoStart: current.autoStart,
      singleInstance: current.singleInstance,
      protocolLinks: current.protocolLinks,
      powerEvents: current.powerEvents,
      hotkeysAvailable: hotkeysAvailable ?? current.hotkeysAvailable,
      foregroundDetection: current.foregroundDetection,
      clipboardPaste: current.clipboardPaste,
      textInjection: current.textInjection,
      secureFieldGuard: current.secureFieldGuard,
      overlay: current.overlay,
      alwaysOnTop: current.alwaysOnTop,
      titleBarCaptionMode: titleBarCaptionMode ?? current.titleBarCaptionMode,
      problems: problems ?? current.problems,
      hotkeyConflicts: hotkeyConflicts ?? current.hotkeyConflicts,
    );
  }
}
