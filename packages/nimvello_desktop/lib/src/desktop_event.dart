/// What a [NimvelloDesktopEvent] reports.
enum NimvelloDesktopEventType {
  /// The user asked to close the window. `data['hidden']` is `true` when the
  /// window was hidden to the tray instead of closed.
  closeRequested,

  /// The system is about to sleep or hibernate.
  suspending,

  /// The system woke up. Reported once per sleep.
  resumed,

  /// A second copy of the app was started; its command line is in
  /// [NimvelloDesktopEvent.arguments].
  secondaryLaunch,

  /// The app was opened through a registered URI scheme;
  /// [NimvelloDesktopEvent.uri] holds the link.
  protocolActivation,

  /// The user activated a notification; [NimvelloDesktopEvent.id] and
  /// [NimvelloDesktopEvent.data] identify it.
  notificationActivation,

  /// A registered trigger/toggle global hotkey was activated.
  /// [NimvelloDesktopEvent.id] identifies the hotkey.
  hotkeyTriggered,

  /// A registered hold (push-to-talk) global hotkey was pressed down.
  /// [NimvelloDesktopEvent.id] identifies the hotkey.
  hotkeyPressed,

  /// A registered hold (push-to-talk) global hotkey was released (or cancelled
  /// on suspend, unregistration, or quit, with `data['cancelled'] == true`).
  /// [NimvelloDesktopEvent.id] identifies the hotkey.
  hotkeyReleased,
}

/// One desktop lifecycle or activation event.
final class NimvelloDesktopEvent {
  const NimvelloDesktopEvent({
    required this.type,
    this.id,
    this.arguments = const [],
    this.uri,
    this.data = const {},
  });

  final NimvelloDesktopEventType type;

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
      'NimvelloDesktopEvent(${type.name}'
      '${id == null ? '' : ', id: $id'}'
      '${arguments.isEmpty ? '' : ', arguments: $arguments'}'
      '${uri == null ? '' : ', uri: $uri'}'
      '${data.isEmpty ? '' : ', data: $data'})';
}
