import '../local_notification_activation.dart';

/// Shows notifications on the device. String ids are the app's own: the same id
/// names the same notification in every run.
abstract class LocalNotificationAdapter {
  /// Gets ready. Never asks for a permission.
  Future<void> init();

  /// Shows a notification now. One with the [id] of a shown notification
  /// replaces it; without an [id] it is a new one.
  ///
  /// [actions] are buttons, which not every platform shows. [silent] suppresses
  /// sound and vibration.
  Future<void> show({
    String? id,
    required String title,
    required String body,
    Map<String, dynamic> payload = const {},
    List<LocalNotificationAction> actions = const [],
    bool silent = false,
  });

  Future<void> schedule({
    required String id,
    required String title,
    required String body,
    required DateTime dateTime,
    Map<String, dynamic> payload = const {},
  });

  /// Removes the shown or scheduled notification with this [id].
  Future<void> cancel(String id);

  Future<void> cancelAll();
}

class LocalNotificationRecord {
  final String id;
  final String title;
  final String body;
  final Map<String, dynamic> payload;
  final List<LocalNotificationAction> actions;
  final bool silent;
  final DateTime? scheduledAt;
  final DateTime createdAt;

  const LocalNotificationRecord({
    required this.id,
    required this.title,
    required this.body,
    this.payload = const {},
    this.actions = const [],
    this.silent = false,
    this.scheduledAt,
    required this.createdAt,
  });
}

/// A [LocalNotificationAdapter] that reports taps and action presses, so that
/// `NotificationService` can route them.
abstract interface class LocalNotificationActivationSource {
  /// Every activation, also the one that launched the app, which waits for the
  /// first listener.
  Stream<LocalNotificationActivation> get activations;
}

/// A [LocalNotificationAdapter] that asks for the permission apart from
/// [LocalNotificationAdapter.init], which must not prompt.
abstract interface class LocalNotificationPermissionRequester {
  Future<bool> requestPermission();
}
