import '../notification_payload.dart';

abstract class PushAdapter {
  String get provider;

  Future<void> init();

  Future<bool> requestPermission();

  Future<String?> getToken();

  Future<void> deleteToken();

  /// Read before [init], so that nothing [init] delivers is lost. Return the
  /// same stream for the whole life of the adapter.
  Stream<PushMessage> get onMessage;

  /// Taps on a notification, also the one that launched the app. Read before
  /// [init] like [onMessage].
  Stream<PushMessage> get onMessageOpenedApp;

  Future<void> dispose();
}

/// A [PushAdapter] that can also tell when the provider replaces the device
/// token. `NotificationService` then registers the new token with the server.
///
/// Optional, so that an adapter whose token never changes needs nothing.
abstract interface class PushTokenRefreshSource {
  /// New device tokens. Readable before [PushAdapter.init].
  Stream<String> get onTokenRefresh;
}
