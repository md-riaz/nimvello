import 'dart:async';

/// An action button on a local notification.
class LocalNotificationAction {
  const LocalNotificationAction({
    required this.id,
    required this.label,
    this.textInputPlaceholder,
  });

  /// Reported as [LocalNotificationActivation.actionId].
  final String id;

  /// The button label.
  final String label;

  /// When non-null, the button has a text field, and what the user typed comes
  /// back with the activation.
  final String? textInputPlaceholder;
}

/// A tap on a local notification or on one of its actions.
class LocalNotificationActivation {
  const LocalNotificationActivation({
    required this.id,
    this.actionId,
    this.input,
    this.payload = const {},
    this.data = const {},
  });

  /// The string id the notification was shown or scheduled with.
  final String id;

  /// The tapped action, or `null` for a tap on the notification itself.
  final String? actionId;

  /// The text the user typed into the action's text field.
  final String? input;

  /// The payload of the notification.
  final Map<String, dynamic> payload;

  /// What the platform reports on top, such as the values of the Windows text
  /// inputs, keyed by action id.
  final Map<String, dynamic> data;

  /// This activation with another payload.
  LocalNotificationActivation withPayload(Map<String, dynamic> payload) =>
      LocalNotificationActivation(
        id: id,
        actionId: actionId,
        input: input,
        payload: payload,
        data: data,
      );
}

/// The stream behind `activations`: it keeps what nobody can hear yet and drops
/// what is reported twice. Adapters and their test doubles share it, so that
/// they deliver alike.
class LocalNotificationActivationBuffer {
  static const _duplicateWindow = Duration(seconds: 2);

  late final StreamController<LocalNotificationActivation> _controller =
      StreamController<LocalNotificationActivation>.broadcast(onListen: _flush);
  final _waiting = <LocalNotificationActivation>[];
  final _recent = <(String, String?), DateTime>{};

  Stream<LocalNotificationActivation> get stream => _controller.stream;

  /// Delivers [activation] to the listeners. Without one it is dropped, or
  /// with [retain] kept for the first one.
  ///
  /// The same notification and action within two seconds is delivered once: a
  /// platform can report the tap that launched the app a second time.
  void add(LocalNotificationActivation activation, {bool retain = false}) {
    final now = DateTime.now();
    _recent.removeWhere((_, at) => now.difference(at) >= _duplicateWindow);
    final key = (activation.id, activation.actionId);
    if (_recent.containsKey(key)) return;
    if (_controller.hasListener) {
      _controller.add(activation);
    } else if (retain) {
      _waiting.add(activation);
    } else {
      return;
    }
    _recent[key] = now;
  }

  /// Forgets what waits for a listener.
  void clear() {
    _waiting.clear();
    _recent.clear();
  }

  void _flush() {
    _waiting
      ..forEach(_controller.add)
      ..clear();
  }
}
