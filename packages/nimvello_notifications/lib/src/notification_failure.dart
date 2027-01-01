import 'package:nimvello_core/nimvello_core.dart';

/// What `NotificationService` was doing when something failed that no caller
/// was waiting for.
enum NotificationOperation {
  /// Getting an adapter ready.
  start,

  /// Listening for messages, taps and presses.
  listen,

  /// Asking for the permission to show notifications.
  permission,

  /// Registering the device token with the server.
  deviceToken,

  /// Loading the notifications.
  fetch,

  /// Marking a tapped notification as read.
  markRead,

  /// Showing a push message that arrived while the app was open.
  foregroundMessage,

  /// Opening what a tapped notification points to.
  tap,

  /// Stopping the notifications of the user at logout.
  signOut,
}

/// A failure of `NotificationService` that was not thrown to anyone: see
/// `NotificationService.lastFailure`.
final class NotificationFailure {
  const NotificationFailure(this.operation, this.failure);

  final NotificationOperation operation;

  /// Why. Its `cause` is for logs.
  final NimvelloFailure failure;

  @override
  String toString() => 'NotificationFailure(${operation.name}, $failure)';
}
