/// What a [DesktopEvent] reports.
enum DesktopEventType {
  /// The user asked to close the window. `data['hidden']` is `true` when the
  /// window was hidden to the tray instead of closed.
  closeRequested,

  /// The system is about to sleep or hibernate.
  suspending,

  /// The system woke up. Reported once per sleep.
  resumed,

  /// A second copy of the app was started; its command line is in
  /// [DesktopEvent.arguments].
  secondaryLaunch,

  /// The app was opened through a registered URI scheme;
  /// [DesktopEvent.uri] holds the link.
  protocolActivation,

  /// The user activated a notification; [DesktopEvent.id] and
  /// [DesktopEvent.data] identify it.
  notificationActivation,

  /// A registered trigger/toggle global hotkey was activated.
  /// [DesktopEvent.id] identifies the hotkey.
  hotkeyTriggered,

  /// A registered hold (push-to-talk) global hotkey was pressed down.
  /// [DesktopEvent.id] identifies the hotkey.
  hotkeyPressed,

  /// A registered hold (push-to-talk) global hotkey was released (or cancelled
  /// on suspend, unregistration, or quit, with `data['cancelled'] == true`).
  /// [DesktopEvent.id] identifies the hotkey.
  hotkeyReleased,

  /// Windows is ending the session, and the process may end at once.
  /// `data['intent']` is `systemShutdown`, or `updateRestart` when an installer
  /// closes the app. Not reported on macOS or Linux.
  sessionEnding,
}

/// One desktop lifecycle or activation event.
final class DesktopEvent {
  const DesktopEvent({
    required this.type,
    this.id,
    this.arguments = const [],
    this.uri,
    this.data = const {},
  });

  final DesktopEventType type;

  /// Identifies an activation, so the same one delivered twice is reported
  /// once. `null` for lifecycle events.
  final String? id;

  /// The command line of a secondary launch, exactly as it was passed.
  final List<String> arguments;

  /// The link of a protocol activation.
  final Uri? uri;

  /// Extra JSON-compatible details.
  final Map<String, Object?> data;

  @override
  String toString() =>
      'DesktopEvent(${type.name}'
      '${id == null ? '' : ', id: $id'}'
      '${arguments.isEmpty ? '' : ', arguments: $arguments'}'
      '${uri == null ? '' : ', uri: $uri'}'
      '${data.isEmpty ? '' : ', data: $data'})';
}
