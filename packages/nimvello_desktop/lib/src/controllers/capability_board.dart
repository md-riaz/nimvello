import '../service.dart';
import 'contracts.dart';

/// Holds the published [DesktopCapabilities]. The startup phases publish whole
/// snapshots; [refresh] republishes the values that change at runtime, which it
/// reads from their owners.
final class CapabilityBoard implements CapabilityReporter {
  CapabilityBoard({
    required this._captionMode,
    required this._hotkeysAvailable,
    required this._hotkeyConflicts,
  });

  final TitleBarCaptionMode Function() _captionMode;
  final bool Function() _hotkeysAvailable;
  final Map<String, String> Function() _hotkeyConflicts;

  DesktopCapabilities _capabilities = const DesktopCapabilities();

  @override
  DesktopCapabilities get capabilities => _capabilities;

  void publish(DesktopCapabilities capabilities) =>
      _capabilities = capabilities;

  @override
  void refresh({Map<String, String>? problems}) {
    final current = _capabilities;
    _capabilities = DesktopCapabilities(
      window: current.window,
      tray: current.tray,
      autoStart: current.autoStart,
      singleInstance: current.singleInstance,
      protocolLinks: current.protocolLinks,
      powerEvents: current.powerEvents,
      hotkeysAvailable: _hotkeysAvailable(),
      foregroundDetection: current.foregroundDetection,
      clipboardPaste: current.clipboardPaste,
      textInjection: current.textInjection,
      secureFieldGuard: current.secureFieldGuard,
      overlay: current.overlay,
      alwaysOnTop: current.alwaysOnTop,
      titleBarCaptionMode: _captionMode(),
      problems: problems == null
          ? current.problems
          : Map.unmodifiable(problems),
      hotkeyConflicts: Map.unmodifiable(_hotkeyConflicts()),
    );
  }
}
