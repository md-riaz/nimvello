/// The narrow views the desktop controllers have of each other. Each piece of
/// state has one owner; everyone else reads it through one of these.
library;

import '../event.dart';
import '../service.dart';

/// Whether the coordinator has been disposed.
abstract interface class DisposalState {
  bool get isDisposed;
}

/// The one [DisposalState], set by the coordinator when it is disposed.
final class Disposal implements DisposalState {
  @override
  bool isDisposed = false;
}

/// Lets a controller wait for the startup phase its call depends on.
abstract interface class StartupReadiness {
  /// Completes once the window is set up, starting that phase if needed.
  Future<void> windowReady();

  /// Completes once everything is set up, starting it if needed.
  Future<void> ready();

  /// Completes once a startup the app began is done. Does not begin one.
  Future<void> startedReady();
}

/// What the session is going through, for work that has to pause for it.
abstract interface class SessionConditions {
  /// Whether a quit is recording the exit or closing the window.
  bool get isExiting;

  /// Whether the system is suspended.
  bool get isAsleep;
}

/// The published [DesktopCapabilities].
abstract interface class CapabilityReporter {
  DesktopCapabilities get capabilities;

  /// Reports why [name] is unavailable, or with `null` that it no longer is.
  /// Every other problem is left as it is.
  void setProblem(String name, String? problem);

  void setCaptionMode(TitleBarCaptionMode mode);

  void setHotkeys({
    required bool available,
    required Map<String, String> conflicts,
  });
}

/// Where lifecycle events are reported.
abstract interface class DesktopEventSink {
  void emit(DesktopEvent event);
}
