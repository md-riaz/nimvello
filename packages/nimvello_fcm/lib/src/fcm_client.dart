import 'package:firebase_messaging/firebase_messaging.dart';

/// A thin seam around the static `firebase_messaging` plugin surface.
///
/// `firebase_messaging`'s platform channel calls (`FirebaseMessaging.instance`,
/// `FirebaseMessaging.onMessage`, ...) don't work under `flutter test` because
/// there's no real platform behind them. [FcmAdapter] never talks to
/// `firebase_messaging` directly — it only calls through an [FcmClient], so
/// tests can inject a fake implementation and exercise the adapter's logic
/// (stream mapping, provider id, dispose semantics) fully headlessly.
///
/// The default, real implementation is [FirebaseMessagingClient].
abstract class FcmClient {
  /// Requests notification permission from the user and reports whether it
  /// was granted (`true` for both `authorized` and `provisional`).
  Future<bool> requestPermission();

  /// Returns the current FCM registration token, or `null` if unavailable.
  Future<String?> getToken();

  /// Deletes the current FCM registration token.
  Future<void> deleteToken();

  /// Messages received while the app is in the foreground.
  Stream<RemoteMessage> get onMessage;

  /// Messages that caused the user to tap a notification and open the app
  /// while it was running in the background (but not terminated).
  Stream<RemoteMessage> get onMessageOpenedApp;

  /// The message that caused the app to launch from a terminated state by
  /// the user tapping a notification, or `null` if the app wasn't launched
  /// this way.
  ///
  /// `onMessageOpenedApp` never fires for this case -- a cold start doesn't
  /// have anything listening yet by the time the tap happens -- so this is
  /// the only way to observe a terminated-app notification tap.
  Future<RemoteMessage?> getInitialMessage();
}

/// An [FcmClient] that also reports replaced tokens. Apart from [FcmClient], so
/// that existing implementations of it keep working.
abstract interface class FcmTokenRefreshClient implements FcmClient {
  Stream<String> get onTokenRefresh;
}

/// The real [FcmClient], backed by `FirebaseMessaging.instance`.
///
/// Requires `Firebase.initializeApp()` to have already run (typically in
/// `main()`, before `Nimvello.boot()`) — this class does not initialize
/// Firebase itself.
class FirebaseMessagingClient implements FcmTokenRefreshClient {
  final FirebaseMessaging _messaging;

  FirebaseMessagingClient({FirebaseMessaging? messaging})
    : _messaging = messaging ?? FirebaseMessaging.instance;

  @override
  Future<bool> requestPermission() async {
    final settings = await _messaging.requestPermission();
    return settings.authorizationStatus == AuthorizationStatus.authorized ||
        settings.authorizationStatus == AuthorizationStatus.provisional;
  }

  @override
  // register/onRegistered provide an installation ID, not an FCM token.
  // ignore: deprecated_member_use
  Future<String?> getToken() => _messaging.getToken();

  @override
  // unregister targets an installation ID rather than an FCM token.
  // ignore: deprecated_member_use
  Future<void> deleteToken() => _messaging.deleteToken();

  @override
  // onRegistered reports installation IDs, not FCM tokens.
  // ignore: deprecated_member_use
  Stream<String> get onTokenRefresh => _messaging.onTokenRefresh;

  @override
  Stream<RemoteMessage> get onMessage => FirebaseMessaging.onMessage;

  @override
  Stream<RemoteMessage> get onMessageOpenedApp =>
      FirebaseMessaging.onMessageOpenedApp;

  @override
  Future<RemoteMessage?> getInitialMessage() => _messaging.getInitialMessage();
}
