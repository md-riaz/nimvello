import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show WidgetsBinding;
import 'package:get/get.dart';

import 'package:nimvello_auth/nimvello_auth.dart';

import '../features/feature_service.dart';
import '../permissions/permission_service.dart';
import '../routing/nav.dart';
import 'notification_repository.dart';

import 'package:nimvello_notifications/nimvello_notifications.dart';

/// Called when a notification is tapped so the presentation layer can decide
/// where to navigate. Return without navigating to suppress the built-in
/// routing entirely.
typedef NotificationTapHandler = Future<void> Function(
  NotificationPayload notification,
);

class NotificationService {
  final NotificationRepository repository;
  final PushAdapter pushAdapter;
  final LocalNotificationAdapter localAdapter;
  final AuthService auth;
  final FeatureService feature;
  final PermissionService permission;
  final NimvelloNav nav;
  final NotificationConfig config;

  /// Optional presentation-layer navigation handler. When provided, the service
  /// delegates all tap routing to it instead of navigating itself — keeping
  /// navigation policy out of this state/service class. When null, the service
  /// falls back to config-driven routing (see [NotificationConfig]).
  final NotificationTapHandler? onNotificationTap;

  NotificationService({
    required this.repository,
    required this.pushAdapter,
    required this.localAdapter,
    required this.auth,
    required this.feature,
    required this.permission,
    required this.nav,
    required this.config,
    this.onNotificationTap,
  });

  final RxList<NotificationPayload> notifications = <NotificationPayload>[].obs;
  final RxInt unreadCount = 0.obs;
  final RxBool permissionGranted = false.obs;
  final RxBool initialized = false.obs;
  final RxnString pushToken = RxnString();
  final Rxn<NotificationEvent> lastEvent = Rxn<NotificationEvent>();

  StreamSubscription<PushMessage>? _foregroundSubscription;
  StreamSubscription<PushMessage>? _openedSubscription;
  StreamSubscription<String>? _tokenSubscription;
  StreamSubscription<Map<String, dynamic>>? _localTapSubscription;

  /// The latest tap that waits for the app to be on screen.
  FutureOr<void> Function()? _pendingOpen;

  /// How long a logout waits for each step of [disposeForUser] that needs the
  /// network.
  static const _disposeTimeout = Duration(seconds: 5);

  /// Counts the calls of [disposeForUser]. Work that was started before one
  /// must not bring anything of the last user back.
  int _disposals = 0;

  /// The start that runs now, whether it asks for a permission, and the part
  /// of it that talks to the adapters.
  Future<void>? _starting;
  bool _startingWithPrompt = false;
  Future<void>? _startingAdapters;

  /// Starts the adapters, listens for messages and taps, and loads the
  /// notifications of the signed-in user. A call while one runs joins it.
  ///
  /// With [prompt] `false` nothing asks for a permission, and no device token
  /// is registered until [requestPermission] is called. `Nimvello.boot()` and
  /// the login pass [NotificationConfig.requestPermissionAfterLogin].
  Future<void> initForUser({bool prompt = true}) async {
    if (!config.enabled) return;
    if (initialized.value) {
      // Started without asking, and now the caller asks.
      if (prompt && !permissionGranted.value) await requestPermission();
      return;
    }
    if (_starting case final running?) {
      final asked = _startingWithPrompt;
      final disposals = _disposals;
      await running;
      if (prompt && !asked && disposals == _disposals) {
        if (!permissionGranted.value) await requestPermission();
      }
      return;
    }

    _startingWithPrompt = prompt;
    final start = _initialize(prompt);
    _starting = start;
    try {
      await start;
    } finally {
      if (identical(_starting, start)) _starting = null;
    }
  }

  Future<void> _initialize(bool prompt) async {
    final disposals = _disposals;

    // Before init(), which may deliver the tap that launched the app.
    _listen();
    final adapters = _startingAdapters = _startAdapters(prompt, disposals);
    await adapters;
    if (disposals != _disposals) return;
    // For an adapter whose streams only exist after init().
    _listen();

    await fetch();
    if (disposals == _disposals) initialized.value = true;
  }

  Future<void> _startAdapters(bool prompt, int disposals) async {
    // A logout can come at any await, and then nothing more may be asked for.
    bool stale() => disposals != _disposals;
    await _start('Local notifications', () async {
      await localAdapter.init();
      if (prompt && !stale()) await _requestLocalPermission();
    });
    if (stale()) return;
    await _start('Push notifications', () async {
      await pushAdapter.init();
      if (!prompt || stale()) return;
      await _requestPushPermission();
      if (!stale() && permissionGranted.value) await registerDeviceToken();
    });
  }

  /// Runs [start] and goes on without it when it fails: an adapter doesn't
  /// support every platform, or isn't set up yet.
  Future<void> _start(String what, Future<void> Function() start) async {
    try {
      await start();
    } catch (error) {
      debugPrint('$what did not start: $error');
    }
  }

  /// Asks for the permission to show notifications. Once it is granted, the
  /// device token is registered.
  Future<bool> requestPermission() async {
    if (!config.enabled) {
      permissionGranted.value = false;
      return false;
    }

    await _start('Local notification permission', _requestLocalPermission);
    final granted = await _requestPushPermission();
    // initForUser() registers the token itself.
    if (granted && initialized.value) {
      await _start('Push token', registerDeviceToken);
    }
    return granted;
  }

  Future<bool> _requestPushPermission() async {
    final disposals = _disposals;
    final granted = await pushAdapter.requestPermission();
    if (disposals == _disposals) permissionGranted.value = granted;
    return granted;
  }

  Future<void> _requestLocalPermission() async {
    if (localAdapter case final LocalNotificationPermissionRequester local) {
      await local.requestPermission();
    }
  }

  Future<void> registerDeviceToken() async {
    if (!config.enabled) return;

    final disposals = _disposals;
    final token = await pushAdapter.getToken();
    if (disposals == _disposals) await _registerToken(token);
  }

  Future<void> _registerToken(String? token) async {
    if (token == null || token.isEmpty) return;

    pushToken.value = token;
    try {
      await repository.registerDeviceToken(
        token: token,
        provider: pushAdapter.provider,
        platform: NimvelloPlatform.current,
      );
    } catch (error) {
      // best-effort; local state still updates
      debugPrint('The device token was not registered: $error');
    }
  }

  Future<void> fetch() async {
    if (!config.enabled) return;
    final disposals = _disposals;

    try {
      final result = await repository.index();
      if (disposals != _disposals) return;
      notifications.assignAll(result);
    } catch (error) {
      // best-effort; local state still updates
      debugPrint('The notifications did not load: $error');
    }
    _recalculateUnread();
  }

  /// Marks the notification as read at once, and as unread again when the
  /// server does not confirm it.
  Future<void> markAsRead(String id) async {
    if (!config.enabled) return;

    await _markRead((item) => item.id == id, () => repository.markAsRead(id));
  }

  Future<void> markAllAsRead() async {
    if (!config.enabled) return;

    await _markRead((_) => true, repository.markAllAsRead);
  }

  Future<void> _markRead(
    bool Function(NotificationPayload item) matches,
    Future<void> Function() send,
  ) async {
    final disposals = _disposals;
    final now = DateTime.now();
    final unread = <NotificationPayload, NotificationPayload>{};
    for (var i = 0; i < notifications.length; i++) {
      final item = notifications[i];
      if (item.readAt != null || !matches(item)) continue;
      final read = item.copyWith(readAt: now);
      unread[read] = item;
      notifications[i] = read;
    }
    _recalculateUnread();

    try {
      await send();
    } catch (error) {
      debugPrint('Notifications were not marked as read: $error');
      if (disposals != _disposals) return;
      // An item a fetch() replaced meanwhile already shows the server's state.
      for (var i = 0; i < notifications.length; i++) {
        final before = unread[notifications[i]];
        if (before != null) notifications[i] = before;
      }
      _recalculateUnread();
    }
  }

  Future<void> showLocal({
    required String title,
    required String body,
    Map<String, dynamic> payload = const {},
  }) async {
    if (!config.enabled) return;

    await localAdapter.show(title: title, body: body, payload: payload);
    lastEvent.value = NotificationEvent(
      type: NotificationEventType.localShown,
      data: payload,
    );
  }

  Future<void> scheduleLocal({
    required String id,
    required String title,
    required String body,
    required DateTime dateTime,
    Map<String, dynamic> payload = const {},
  }) async {
    if (!config.enabled) return;

    await localAdapter.schedule(
      id: id,
      title: title,
      body: body,
      dateTime: dateTime,
      payload: payload,
    );
    lastEvent.value = NotificationEvent(
      type: NotificationEventType.localScheduled,
      data: {'id': id, ...payload},
    );
  }

  Future<void> cancelLocal(String id) {
    return localAdapter.cancel(id);
  }

  Future<void> cancelAllLocal() {
    return localAdapter.cancelAll();
  }

  bool canHandleNotification(NotificationPayload notification) {
    if (!auth.check) return false;

    final requiredFeature = notification.feature;
    if (requiredFeature != null &&
        requiredFeature.isNotEmpty &&
        !feature.enabled(requiredFeature)) {
      return false;
    }

    final requiredPermission = notification.permission;
    if (requiredPermission != null &&
        requiredPermission.isNotEmpty &&
        !permission.can(requiredPermission)) {
      return false;
    }

    return true;
  }

  /// Opens what [notification] points to. A tap that arrives before the app is
  /// on screen, such as the one that launched it, waits for that.
  Future<void> handleTap(NotificationPayload notification) async {
    lastEvent.value = NotificationEvent(
      type: NotificationEventType.tapped,
      notification: notification,
    );

    // Delegate navigation to the app when a handler is wired.
    final handler = onNotificationTap;
    if (handler != null) {
      if (auth.check && canHandleNotification(notification)) {
        await _markTapped(notification);
      }
      // The handler may use a router of its own, so any widget tree will do.
      await _whenOnScreen(
        () => Get.key.currentState != null || _hasWidgets,
        () => handler(notification),
      );
      return;
    }

    // Built-in fallback routing, using configurable routes (not hardcoded).
    final String? route;
    if (!auth.check) {
      route = config.unauthenticatedRoute;
    } else if (!canHandleNotification(notification)) {
      route = config.forbiddenRoute;
    } else {
      await _markTapped(notification);
      route = notification.route;
    }
    if (route == null || route.isEmpty) return;
    final target = route;
    await _whenOnScreen(
      () => Get.key.currentState != null,
      () => nav.to(target),
    );
  }

  Future<void> _markTapped(NotificationPayload notification) async {
    // A local notification of the app has none.
    if (notification.id.isNotEmpty) await markAsRead(notification.id);
  }

  bool get _hasWidgets => WidgetsBinding.instance.rootElement != null;

  /// Runs [open] now when [ready], else after the first frame that is. Does not
  /// wait for that frame, which may never come.
  Future<void> _whenOnScreen(
    bool Function() ready,
    FutureOr<void> Function() open,
  ) async {
    // Tests without widgets have no screen to wait for.
    if (Get.testMode || _isReady(ready)) {
      await open();
      return;
    }

    final waiting = _pendingOpen != null;
    _pendingOpen = open;
    if (!waiting) _openAfterFrame(ready, _disposals);
  }

  bool _isReady(bool Function() ready) {
    try {
      // Throws without a binding, and then there is no frame to wait for.
      WidgetsBinding.instance;
    } catch (_) {
      return true;
    }
    return ready();
  }

  void _openAfterFrame(bool Function() ready, int disposals) {
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final open = _pendingOpen;
      // The user of the tap has signed out.
      if (open == null || disposals != _disposals) return;
      if (!ready()) return _openAfterFrame(ready, disposals);
      _pendingOpen = null;
      try {
        await open();
      } catch (error) {
        debugPrint('A notification tap was not opened: $error');
      }
    });
  }

  /// Drops the listeners and whatever still runs, and tells the server
  /// nothing. `Nimvello.reset()` calls this.
  void abandon() {
    _disposals++;
    _pendingOpen = null;
    _starting = null;
    _tokenSubscription?.cancel().ignore();
    _foregroundSubscription?.cancel().ignore();
    _openedSubscription?.cancel().ignore();
    _localTapSubscription?.cancel().ignore();
  }

  Future<void> disposeForUser() async {
    _disposals++;
    _pendingOpen = null;
    final starting = _startingAdapters;
    _starting = null;
    _startingAdapters = null;
    // Let a start in flight finish, so that it cannot undo the teardown below.
    // It may wait for a permission dialog, so not for long.
    await starting?.timeout(_disposeTimeout, onTimeout: () {});
    // Deleting the token may announce a new one, which nobody wants.
    await _tokenSubscription?.cancel();
    _tokenSubscription = null;
    try {
      final token = pushToken.value;
      try {
        if (token != null && token.isNotEmpty) {
          await repository
              .unregisterDeviceToken(token: token)
              .timeout(_disposeTimeout);
        }
      } finally {
        // The server refuses the request when the session expired. Without its
        // token the device still gets no more messages for this user.
        try {
          await pushAdapter.deleteToken().timeout(_disposeTimeout);
        } finally {
          await pushAdapter.dispose().timeout(_disposeTimeout);
        }
      }
    } finally {
      await _foregroundSubscription?.cancel();
      await _openedSubscription?.cancel();
      await _localTapSubscription?.cancel();
      _foregroundSubscription = null;
      _openedSubscription = null;
      _localTapSubscription = null;

      notifications.clear();
      unreadCount.value = 0;
      permissionGranted.value = false;
      initialized.value = false;
      pushToken.value = null;
      lastEvent.value = null;
    }
  }

  void _listen() {
    // A getter that needs init() throws the first time; listen to it later.
    void attempt(String what, void Function() listen) {
      try {
        listen();
      } catch (error) {
        debugPrint('$what are not available: $error');
      }
    }

    attempt('Push messages', _listenToForegroundMessages);
    attempt('Push notification taps', _listenToNotificationOpenedApp);
    attempt('Push token changes', _listenToTokenRefresh);
    attempt('Local notification taps', _listenToLocalTaps);
  }

  void _listenToForegroundMessages() {
    _foregroundSubscription ??= pushAdapter.onMessage.listen((message) async {
      final notification = AppNotification.fromPushMessage(message);
      lastEvent.value = NotificationEvent(
        type: NotificationEventType.foregroundMessage,
        notification: notification,
        message: message,
        data: message.data,
      );

      if (!canHandleNotification(notification)) return;

      if (config.showForegroundRemoteAsLocal) {
        await showLocal(
          title: notification.title,
          body: notification.body,
          payload: _tapPayload(notification),
        );
      }

      if (config.syncInAppNotificationsAfterPush) {
        await fetch();
      }
    });
  }

  void _listenToNotificationOpenedApp() {
    _openedSubscription ??= pushAdapter.onMessageOpenedApp.listen((
      message,
    ) async {
      final notification = AppNotification.fromPushMessage(message);
      lastEvent.value = NotificationEvent(
        type: NotificationEventType.openedApp,
        notification: notification,
        message: message,
        data: message.data,
      );
      await handleTap(notification);
    });
  }

  /// What a tap on the local copy of a push message needs to route like a tap
  /// on the push itself.
  Map<String, dynamic> _tapPayload(AppNotification notification) => {
    ...notification.data,
    if (notification.id.isNotEmpty) 'notification_id': notification.id,
    if (notification.route != null) 'route': notification.route,
    if (notification.feature != null) 'feature': notification.feature,
    if (notification.permission != null) 'permission': notification.permission,
  };

  void _listenToTokenRefresh() {
    if (pushAdapter case final PushTokenRefreshSource source) {
      _tokenSubscription ??= source.onTokenRefresh.listen((token) async {
        // Without the permission no token was registered to replace.
        if (permissionGranted.value) await _registerToken(token);
      }, onError: (Object error) => debugPrint('No new device token: $error'));
    }
  }

  void _listenToLocalTaps() {
    if (localAdapter case final LocalNotificationTapSource source) {
      _localTapSubscription ??= source.onTap.listen((payload) async {
        final notification = AppNotification.fromPushMessage(
          PushMessage(data: payload),
        );
        // Only the id of a server notification can be marked as read, not an
        // `id` the app put into its own payload.
        await handleTap(
          notification.copyWith(
            id: payload['notification_id']?.toString() ?? '',
          ),
        );
      });
    }
  }

  void _recalculateUnread() {
    unreadCount.value = notifications
        .where((item) => item.readAt == null)
        .length;
  }
}

class NimvelloPlatform {
  static String get current {
    if (kIsWeb) return 'web';
    return switch (defaultTargetPlatform) {
      TargetPlatform.android => 'android',
      TargetPlatform.iOS => 'ios',
      TargetPlatform.macOS => 'macos',
      TargetPlatform.windows => 'windows',
      TargetPlatform.linux => 'linux',
      TargetPlatform.fuchsia => 'fuchsia',
    };
  }
}
