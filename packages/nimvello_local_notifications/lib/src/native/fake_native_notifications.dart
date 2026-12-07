import 'dart:async';

import 'native_notification_models.dart';
import 'nimvello_native_notifications.dart';

/// In-memory fake of [NimvelloNativeNotifications] for unit testing.
///
/// Records every call and exposes the state for assertions. Activations can be
/// injected via [simulateActivation].
class FakeNativeNotifications implements NimvelloNativeNotifications {
  bool initialized = false;
  bool disposed = false;

  final List<NimvelloNativeNotification> shown = [];
  final List<String> canceled = [];
  int cancelAllCalls = 0;

  final StreamController<NimvelloNotificationActivation> _activations =
      StreamController<NimvelloNotificationActivation>.broadcast();

  @override
  Stream<NimvelloNotificationActivation> get activations => _activations.stream;

  @override
  Future<void> initialize() async {
    initialized = true;
  }

  @override
  Future<void> show(NimvelloNativeNotification notification) async {
    shown.add(notification);
  }

  @override
  Future<void> cancel(String id) async {
    canceled.add(id);
  }

  @override
  Future<void> cancelAll() async {
    cancelAllCalls++;
  }

  @override
  Future<void> dispose() async {
    disposed = true;
    await _activations.close();
  }

  /// Injects an activation into the [activations] stream.
  void simulateActivation(NimvelloNotificationActivation activation) {
    _activations.add(activation);
  }
}
