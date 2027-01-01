import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show WidgetsBinding;
import 'package:get/get.dart';

import 'package:nimvello_auth/nimvello_auth.dart';
import 'package:nimvello_core/nimvello_core.dart';

import 'adapters/local_notification_adapter.dart';
import 'adapters/push_adapter.dart';
import 'local_notification_activation.dart';
import 'local_notification_owner.dart';
import 'notification_config.dart';
import 'notification_event.dart';
import 'notification_failure.dart';
import 'notification_payload.dart';
import 'notification_repository.dart';
import 'notification_service.dart';

/// The [NotificationService] that `NimvelloNotificationsPlugin` registers: it connects the
/// adapters, [repository] and the signed-in user.
class NimvelloNotify implements NotificationService {
  final NotificationRepository repository;
  final PushAdapter pushAdapter;
  final LocalNotificationAdapter localAdapter;
  final AuthService auth;
  final FeatureCheck feature;
  final PermissionService permission;
  final NimvelloNav nav;
  final NotificationConfig config;

  /// Optional presentation-layer navigation handler. When provided, the service
  /// delegates all tap routing to it instead of navigating itself — keeping
  /// navigation policy out of this state/service class. When null, the service
  /// falls back to config-driven routing (see [NotificationConfig]).
  final NotificationTapHandler? onNotificationTap;

  NimvelloNotify({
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

  @override
  final RxList<NotificationPayload> notifications = <NotificationPayload>[].obs;
  @override
  final RxInt unreadCount = 0.obs;
  @override
  final RxBool permissionGranted = false.obs;
  @override
  final RxBool initialized = false.obs;
  @override
  final RxnString pushToken = RxnString();
  @override
  final Rxn<NotificationEvent> lastEvent = Rxn<NotificationEvent>();
  @override
  final Rxn<NotificationFailure> lastFailure = Rxn<NotificationFailure>();

  StreamSubscription<PushMessage>? _foregroundSubscription;
  StreamSubscription<PushMessage>? _openedSubscription;
  StreamSubscription<String>? _tokenSubscription;
  StreamSubscription<LocalNotificationActivation>? _localSubscription;
  final _actions = LocalNotificationActivationBuffer();

  /// A tap on a user's notification that came while nobody was signed in, such
  /// as the one that launched the app after the session expired. It waits for
  /// the next login, and only its own user gets it.
  LocalNotificationActivation? _heldTap;

  bool _abandoned = false;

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

  @override
  Future<void> initLocal() async {
    if (!config.enabled) return;
    // Before init(), which may deliver the tap that launched the app.
    _listenLocal();
    await _guard(NotificationOperation.start, localAdapter.init);
    // For an adapter whose stream only exists after init().
    if (!_abandoned) _listenLocal(report: true);
  }

  @override
  Future<void> initForUser({bool prompt = true}) async {
    if (!config.enabled) return;
    if (initialized.value) {
      // Started without asking, and now the caller asks.
      if (prompt && !permissionGranted.value) await _askPermission();
      return;
    }
    if (_starting case final running?) {
      final asked = _startingWithPrompt;
      final disposals = _disposals;
      await running;
      if (prompt && !asked && disposals == _disposals) {
        if (!permissionGranted.value) await _askPermission();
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

  Future<void> _askPermission() =>
      _guard(NotificationOperation.permission, requestPermission);

  Future<void> _initialize(bool prompt) async {
    final disposals = _disposals;

    // Before init(), which may deliver the tap that launched the app.
    _listen();
    final adapters = _startingAdapters = _startAdapters(prompt, disposals);
    await adapters;
    if (disposals != _disposals) return;
    // For an adapter whose streams only exist after init().
    _listen(report: true);

    await _guard(NotificationOperation.fetch, fetch);
    if (disposals != _disposals) return;
    initialized.value = true;

    if (_heldTap case final tap?) {
      _heldTap = null;
      // Not awaited: the login does not wait for where the tap leads.
      _openLocal(tap).ignore();
    }
  }

  Future<void> _startAdapters(bool prompt, int disposals) async {
    // A logout can come at any await, and then nothing more may be asked for.
    bool stale() => disposals != _disposals;
    // An adapter doesn't support every platform, or isn't set up yet: go on.
    var started = false;
    await _guard(NotificationOperation.start, () async {
      await localAdapter.init();
      started = true;
    });
    if (started && prompt && !stale()) {
      await _guard(NotificationOperation.permission, _requestLocalPermission);
    }
    if (stale()) return;
    started = false;
    await _guard(NotificationOperation.start, () async {
      await pushAdapter.init();
      started = true;
    });
    if (!started || !prompt || stale()) return;
    await _guard(NotificationOperation.permission, _requestPushPermission);
    if (!stale() && permissionGranted.value) {
      await _guard(NotificationOperation.deviceToken, registerDeviceToken);
    }
  }

  /// Runs work that no caller waits for, and reports what it throws. Nothing is
  /// reported of a user who has signed out since.
  Future<void> _guard(
    NotificationOperation operation,
    Future<void> Function() body,
  ) async {
    final disposals = _disposals;
    try {
      await body();
    } catch (error, stackTrace) {
      if (disposals == _disposals) _report(operation, error, stackTrace);
    }
  }

  void _report(
    NotificationOperation operation,
    Object error,
    StackTrace stackTrace,
  ) {
    if (_abandoned) return;
    final failure = NimvelloFailure.from(error, stackTrace);
    // For an app that does not listen to lastFailure.
    debugPrint('Notifications failed (${operation.name}): $error');
    lastFailure.value = NotificationFailure(operation, failure);
  }

  /// Runs what the app asked for, and throws what fails as a
  /// [NimvelloFailure]. An [Error] is a bug and stays one.
  Future<T> _typed<T>(Future<T> Function() body) async {
    try {
      return await body();
    } on Exception catch (error, stackTrace) {
      Error.throwWithStackTrace(
        NimvelloFailure.from(error, stackTrace),
        stackTrace,
      );
    }
  }

  @override
  Future<bool> requestPermission() async {
    if (!config.enabled) {
      permissionGranted.value = false;
      return false;
    }

    // Not every platform has both: a failing local one does not stop the push.
    await _guard(NotificationOperation.permission, _requestLocalPermission);
    final granted = await _typed(_requestPushPermission);
    // initForUser() registers the token itself.
    if (granted && initialized.value) {
      await _guard(NotificationOperation.deviceToken, registerDeviceToken);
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

  @override
  Future<void> registerDeviceToken() async {
    if (!config.enabled) return;

    final disposals = _disposals;
    await _typed(() async {
      final token = await pushAdapter.getToken();
      if (disposals == _disposals) await _registerToken(token);
    });
  }

  Future<void> _registerToken(String? token) async {
    if (token == null || token.isEmpty) return;

    // Kept when the server does not take it, so that a logout still removes it.
    pushToken.value = token;
    await repository.registerDeviceToken(
      token: token,
      provider: pushAdapter.provider,
      platform: NimvelloPlatform.current,
    );
  }

  @override
  Future<void> fetch() async {
    if (!config.enabled) return;
    final disposals = _disposals;

    final result = await _typed(repository.index);
    if (disposals != _disposals) return;
    notifications.assignAll(result);
    _recalculateUnread();
  }

  @override
  Future<void> markAsRead(String id) async {
    if (!config.enabled) return;

    await _typed(
      () => _markRead((item) => item.id == id, () => repository.markAsRead(id)),
    );
  }

  @override
  Future<void> markAllAsRead() async {
    if (!config.enabled) return;

    await _typed(() => _markRead((_) => true, repository.markAllAsRead));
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
    } catch (_) {
      // An item a fetch() replaced meanwhile already shows the server's state.
      if (disposals == _disposals) {
        for (var i = 0; i < notifications.length; i++) {
          final before = unread[notifications[i]];
          if (before != null) notifications[i] = before;
        }
        _recalculateUnread();
      }
      rethrow;
    }
  }

  // Who may get a press is decided when it is delivered: the session can change
  // while it waits for a listener.
  @override
  Stream<LocalNotificationActivation> get localActions => _actions.stream
      .where((activation) => mayActOnLocal(activation, auth))
      .map(withoutLocalOwner);

  @override
  Future<void> showLocal({
    String? id,
    required String title,
    required String body,
    Map<String, dynamic> payload = const {},
    List<LocalNotificationAction> actions = const [],
    bool silent = false,
  }) async {
    if (!config.enabled) return;

    await _typed(
      () => localAdapter.show(
        id: id,
        title: title,
        body: body,
        payload: _owned(payload),
        actions: actions,
        silent: silent,
      ),
    );
    lastEvent.value = NotificationEvent(
      type: NotificationEventType.localShown,
      data: payload,
    );
  }

  @override
  Future<void> scheduleLocal({
    required String id,
    required String title,
    required String body,
    required DateTime dateTime,
    Map<String, dynamic> payload = const {},
  }) async {
    if (!config.enabled) return;

    await _typed(
      () => localAdapter.schedule(
        id: id,
        title: title,
        body: body,
        dateTime: dateTime,
        payload: _owned(payload),
      ),
    );
    lastEvent.value = NotificationEvent(
      type: NotificationEventType.localScheduled,
      data: {'id': id, ...payload},
    );
  }

  /// [payload] with the signed-in user in it, whom its activations belong to.
  Map<String, dynamic> _owned(Map<String, dynamic> payload) => {
    ...payload,
    if (auth.check && auth.userId != null)
      localNotificationOwnerKey: auth.userId,
  };

  @override
  Future<void> cancelLocal(String id) {
    return _typed(() => localAdapter.cancel(id));
  }

  @override
  Future<void> cancelAllLocal() {
    return _typed(localAdapter.cancelAll);
  }

  @override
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

  @override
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
    await _whenOnScreen(() => nav.isReady, () => nav.to(target));
  }

  Future<void> _markTapped(NotificationPayload notification) async {
    // A local notification of the app has none.
    if (notification.id.isEmpty) return;
    // Failing to mark it does not keep the user from where the tap leads.
    await _guard(
      NotificationOperation.markRead,
      () => markAsRead(notification.id),
    );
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
      await _guard(NotificationOperation.tap, () async => await open());
    });
  }

  @override
  void abandon() {
    _disposals++;
    _abandoned = true;
    _pendingOpen = null;
    _heldTap = null;
    _starting = null;
    _tokenSubscription?.cancel().ignore();
    _foregroundSubscription?.cancel().ignore();
    _openedSubscription?.cancel().ignore();
    _localSubscription?.cancel().ignore();
    _actions.clear();
  }

  @override
  Future<void> disposeForUser() async {
    _disposals++;
    _pendingOpen = null;
    _heldTap = null;
    _actions.clear();
    final starting = _startingAdapters;
    _starting = null;
    _startingAdapters = null;
    // Let a start in flight finish, so that it cannot undo the teardown below.
    // It may wait for a permission dialog, so not for long.
    lastFailure.value = null;
    await _guard(
      NotificationOperation.signOut,
      () async => await starting?.timeout(_disposeTimeout, onTimeout: () {}),
    );
    // Deleting the token may announce a new one, which nobody wants.
    await _tokenSubscription?.cancel();
    _tokenSubscription = null;
    Future<void> step(Future<void> Function() body) => _guard(
      NotificationOperation.signOut,
      () => body().timeout(_disposeTimeout),
    );
    try {
      final token = pushToken.value;
      if (token != null && token.isNotEmpty) {
        await step(() => repository.unregisterDeviceToken(token: token));
      }
      // The server refuses the request when the session expired. Without its
      // token the device still gets no more messages for this user.
      await step(pushAdapter.deleteToken);
      await step(pushAdapter.dispose);
    } finally {
      await _foregroundSubscription?.cancel();
      await _openedSubscription?.cancel();
      _foregroundSubscription = null;
      _openedSubscription = null;
      // The local adapter is the device's, not the user's: its subscription
      // stays. What arrived while the session ended goes.
      _clearUserState();
    }
  }

  @override
  void forgetUser() {
    _disposals++;
    _pendingOpen = null;
    _starting = null;
    _startingAdapters = null;
    _tokenSubscription?.cancel().ignore();
    _foregroundSubscription?.cancel().ignore();
    _openedSubscription?.cancel().ignore();
    _tokenSubscription = null;
    _foregroundSubscription = null;
    _openedSubscription = null;
    lastFailure.value = null;
    _clearUserState();
  }

  void _clearUserState() {
    _actions.clear();
    _heldTap = null;
    notifications.clear();
    unreadCount.value = 0;
    permissionGranted.value = false;
    initialized.value = false;
    pushToken.value = null;
    lastEvent.value = null;
  }

  void _listen({bool report = false}) {
    _attempt(_listenToForegroundMessages, report: report);
    _attempt(_listenToNotificationOpenedApp, report: report);
    _attempt(_listenToTokenRefresh, report: report);
    _listenLocal(report: report);
  }

  void _listenLocal({bool report = false}) =>
      _attempt(_listenToLocalActivations, report: report);

  // A getter that needs init() throws before it; only a failure after init(),
  // when [report] is set, is one.
  void _attempt(void Function() listen, {required bool report}) {
    try {
      listen();
    } catch (error, stackTrace) {
      if (report) _report(NotificationOperation.listen, error, stackTrace);
    }
  }

  void _streamFailed(Object error, StackTrace stackTrace) =>
      _report(NotificationOperation.listen, error, stackTrace);

  void _listenToForegroundMessages() {
    _foregroundSubscription ??= pushAdapter.onMessage.listen(
      (message) => _guard(
        NotificationOperation.foregroundMessage,
        () => _receive(message),
      ),
      onError: _streamFailed,
    );
  }

  Future<void> _receive(PushMessage message) async {
    final notification = AppNotification.fromPushMessage(message);
    lastEvent.value = NotificationEvent(
      type: NotificationEventType.foregroundMessage,
      notification: notification,
      message: message,
      data: message.data,
    );

    if (!canHandleNotification(notification)) return;

    if (config.showForegroundRemoteAsLocal) {
      await _guard(
        NotificationOperation.foregroundMessage,
        () => showLocal(
          title: notification.title,
          body: notification.body,
          payload: _tapPayload(notification),
        ),
      );
    }

    if (config.syncInAppNotificationsAfterPush) {
      await _guard(NotificationOperation.fetch, fetch);
    }
  }

  void _listenToNotificationOpenedApp() {
    _openedSubscription ??= pushAdapter.onMessageOpenedApp.listen(
      (message) => _guard(NotificationOperation.tap, () async {
        final notification = AppNotification.fromPushMessage(message);
        lastEvent.value = NotificationEvent(
          type: NotificationEventType.openedApp,
          notification: notification,
          message: message,
          data: message.data,
        );
        await handleTap(notification);
      }),
      onError: _streamFailed,
    );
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
      _tokenSubscription ??= source.onTokenRefresh.listen(
        (token) => _guard(NotificationOperation.deviceToken, () async {
          // Without the permission no token was registered to replace.
          if (permissionGranted.value) await _registerToken(token);
        }),
        onError: (Object error, StackTrace stackTrace) =>
            _report(NotificationOperation.deviceToken, error, stackTrace),
      );
    }
  }

  void _listenToLocalActivations() {
    if (localAdapter case final LocalNotificationActivationSource source) {
      _localSubscription ??= source.activations.listen(
        _openLocal,
        onError: _streamFailed,
      );
    }
  }

  Future<void> _openLocal(LocalNotificationActivation activation) =>
      _guard(NotificationOperation.tap, () => _route(activation));

  Future<void> _route(LocalNotificationActivation activation) async {
    // An action does something, so localActions checks who it belongs to.
    if (activation.actionId != null) {
      _actions.add(activation, retain: true);
      return;
    }

    // A tap only navigates: it is dropped when it is surely another user's.
    final owner = localOwnerOf(activation);
    if (owner != null) {
      if (!auth.check) {
        _heldTap = activation;
        return;
      }
      if (owner != auth.userId) return;
    }
    final payload = withoutLocalOwner(activation).payload;
    final notification = AppNotification.fromPushMessage(
      PushMessage(data: payload),
    );
    await handleTap(
      notification.copyWith(
        // Only the id of a server notification can be marked as read, not an
        // `id` the app put into its own payload.
        id: payload['notification_id']?.toString() ?? '',
        data: {
          ...notification.data,
          'local_notification_id': activation.id,
          if (activation.data.isNotEmpty)
            'local_notification_data': activation.data,
        },
      ),
    );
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
