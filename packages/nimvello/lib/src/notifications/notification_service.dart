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

  /// Gets the local notifications of the device ready and listens to their taps
  /// and presses, which needs no user. It never asks for a permission.
  /// `Nimvello.boot()` calls this while nobody is signed in; [initForUser] does
  /// the same for a user.
  Future<void> initLocal();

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

  /// Shows a notification on the device. One with the [id] of a shown
  /// notification replaces it, [actions] are its buttons and [silent]
  /// suppresses sound and vibration.
  ///
  /// The notification belongs to the signed-in user: its taps and actions
  /// reach nobody else. A notification shown while signed out belongs to
  /// nobody.
  Future<void> showLocal({
    String? id,
    required String title,
    required String body,
    Map<String, dynamic> payload = const {},
    List<LocalNotificationAction> actions = const [],
    bool silent = false,
  });

  Future<void> scheduleLocal({
    required String id,
    required String title,
    required String body,
    required DateTime dateTime,
    Map<String, dynamic> payload = const {},
  });

  /// The presses of the actions of local notifications. A tap on the
  /// notification itself goes to [handleTap] instead.
  ///
  /// A press waits for the first listener, such as the one that launched the
  /// app, and is forgotten at logout. It is delivered only when the
  /// notification belongs to the user who is signed in when it is delivered,
  /// or, shown signed out, while nobody is.
  Stream<LocalNotificationActivation> get localActions;

  Future<void> cancelLocal(String id);

  Future<void> cancelAllLocal();

  /// Whether the signed-in user may open [notification]: its feature is
  /// enabled and they have its permission.
  bool canHandleNotification(NotificationPayload notification);

  /// Opens what [notification] points to. A tap that arrives before the app is
  /// on screen, such as the one that launched it, waits for that.
  Future<void> handleTap(NotificationPayload notification);

  /// Stops everything of the signed-in user and clears the state. A logout
  /// calls this; a later [initForUser] starts again. Local taps and presses are
  /// still heard.
  Future<void> disposeForUser();

  /// Drops the listeners and whatever still runs, and tells the server
  /// nothing. `Nimvello.reset()` calls this, and a `boot` that replaces this
  /// service. It is not used again afterwards.
  void abandon();
}
