import 'package:get/get.dart';
import 'package:nimvello_notifications/nimvello_notifications.dart';

/// Called when a notification is tapped so the presentation layer can decide
/// where to navigate. Return without navigating to suppress the built-in
/// routing entirely.
typedef NotificationTapHandler = Future<void> Function(
  NotificationPayload notification,
);

/// The notifications of the signed-in user: what `Nimvello.notify` returns.
///
/// The one `boot` registers is a `NimvelloNotify`. `boot(notify:)` replaces it,
/// which tests do with a `FakeNotificationService`.
///
/// The state is observable, so an `Obx` that reads it rebuilds.
abstract interface class NotificationService {
  RxList<NotificationPayload> get notifications;

  RxInt get unreadCount;

  RxBool get permissionGranted;

  /// Whether [initForUser] has finished for the signed-in user.
  RxBool get initialized;

  /// The device token of this user, `null` while there is none.
  RxnString get pushToken;

  Rxn<NotificationEvent> get lastEvent;

  /// Starts listening for messages and taps, and loads the notifications of
  /// the signed-in user. A call while one runs joins it.
  ///
  /// With [prompt] `false` nothing asks for a permission, and no device token
  /// is registered until [requestPermission] is called. `Nimvello.boot()` and
  /// the login pass `NotificationConfig.requestPermissionAfterLogin`, and call
  /// this only when `NotificationConfig.enabled` is true.
  Future<void> initForUser({bool prompt = true});

  /// Asks for the permission to show notifications. Once it is granted, the
  /// device token is registered.
  Future<bool> requestPermission();

  /// Tells the server the device token of this user.
  Future<void> registerDeviceToken();

  /// Loads [notifications] again.
  Future<void> fetch();

  /// Marks the notification as read at once, and as unread again when the
  /// server does not confirm it.
  Future<void> markAsRead(String id);

  /// Like [markAsRead], for every notification.
  Future<void> markAllAsRead();

  Future<void> showLocal({
    required String title,
    required String body,
    Map<String, dynamic> payload = const {},
  });

  Future<void> scheduleLocal({
    required String id,
    required String title,
    required String body,
    required DateTime dateTime,
    Map<String, dynamic> payload = const {},
  });

  Future<void> cancelLocal(String id);

  Future<void> cancelAllLocal();

  /// Whether the signed-in user may open [notification]: its feature is
  /// enabled and they have its permission.
  bool canHandleNotification(NotificationPayload notification);

  /// Opens what [notification] points to. A tap that arrives before the app is
  /// on screen, such as the one that launched it, waits for that.
  Future<void> handleTap(NotificationPayload notification);

  /// Stops everything of the signed-in user and clears the state. A logout
  /// calls this; a later [initForUser] starts again.
  Future<void> disposeForUser();

  /// Drops the listeners and whatever still runs, and tells the server
  /// nothing. `Nimvello.reset()` calls this, and a `boot` that replaces this
  /// service. It is not used again afterwards.
  void abandon();
}
