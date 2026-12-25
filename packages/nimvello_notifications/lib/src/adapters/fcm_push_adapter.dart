import 'dart:async';

import '../notification_payload.dart';
import 'push_adapter.dart';

/// A [PushAdapter] wired by dependency injection: the caller provides
/// closures backed by Firebase Messaging (or any other provider) so that the
/// core Nimvello package stays free of mandatory Firebase dependencies.
///
/// ## Setup
///
/// In your app, add `firebase_messaging` to pubspec.yaml, initialise Firebase,
/// then pass the Firebase-backed closures:
///
/// ```dart
/// import 'package:firebase_messaging/firebase_messaging.dart';
///
/// PushMessage _fromFcm(RemoteMessage msg) => PushMessage(
///   id: msg.messageId ?? '',
///   title: msg.notification?.title ?? '',
///   body: msg.notification?.body ?? '',
///   data: msg.data,
/// );
///
/// final pushAdapter = FcmPushAdapter(
///   getToken: () => FirebaseMessaging.instance.getToken(),
///   deleteToken: () => FirebaseMessaging.instance.deleteToken(),
///   requestPermission: () async {
///     final s = await FirebaseMessaging.instance.requestPermission();
///     return s.authorizationStatus == AuthorizationStatus.authorized;
///   },
///   onMessage: FirebaseMessaging.onMessage.map(_fromFcm),
///   onMessageOpenedApp: FirebaseMessaging.onMessageOpenedApp.map(_fromFcm),
///   onTokenRefresh: FirebaseMessaging.instance.onTokenRefresh,
/// );
/// ```
///
/// Then pass it to `Nimvello.boot`:
/// ```dart
/// await Nimvello.boot(
///   config: config,
///   pushAdapter: pushAdapter,
/// );
/// ```
class FcmPushAdapter implements PushAdapter, PushTokenRefreshSource {
  final Future<String?> Function() _getToken;
  final Future<void> Function() _deleteToken;
  final Future<bool> Function() _requestPermission;
  final Stream<PushMessage> _onMessage;
  final Stream<PushMessage> _onMessageOpenedApp;
  final Stream<String> _onTokenRefresh;
  final Future<void> Function()? _onDispose;

  FcmPushAdapter({
    required this._getToken,
    required this._deleteToken,
    required this._requestPermission,
    required this._onMessage,
    required this._onMessageOpenedApp,
    this._onTokenRefresh = const Stream<String>.empty(),
    this._onDispose,
  });

  @override
  Stream<String> get onTokenRefresh => _onTokenRefresh;

  @override
  String get provider => 'fcm';

  @override
  Future<void> init() async {}

  @override
  Future<bool> requestPermission() => _requestPermission();

  @override
  Future<String?> getToken() => _getToken();

  @override
  Future<void> deleteToken() => _deleteToken();

  @override
  Stream<PushMessage> get onMessage => _onMessage;

  @override
  Stream<PushMessage> get onMessageOpenedApp => _onMessageOpenedApp;

  @override
  Future<void> dispose() async => _onDispose?.call();
}
