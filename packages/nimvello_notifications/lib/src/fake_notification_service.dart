import 'dart:convert';

import 'package:get/get.dart';
import 'package:nimvello_auth/nimvello_auth.dart';
import 'package:nimvello_core/nimvello_core.dart';

import 'adapters/local_notification_adapter.dart';
import 'local_notification_activation.dart';
import 'local_notification_owner.dart';
import 'notification_event.dart';
import 'notification_failure.dart';
import 'notification_payload.dart';
import 'notification_service.dart';

/// A [NotificationService] that keeps everything in memory and records what
/// the app asked for. It needs no adapter, server or widget.
///
/// ```dart
/// final notify = FakeNotificationService(notifications: [notification]);
/// await Nimvello.testBoot(
///   plugins: [NimvelloNotificationsPlugin(service: notify)],
/// );
/// await NimvelloNotifications.notify.markAllAsRead();
/// expect(notify.unreadCount.value, 0);
/// ```
///
/// The plugin calls [initForUser] at startup and at a login only when its
/// `NotificationConfig.enabled` is true.
class FakeNotificationService implements NotificationService {
  FakeNotificationService({
    Iterable<NotificationPayload> notifications = const [],
    this.grantsPermission = true,
    this.token,
    this.canHandle = true,
    this.failure,
  }) : notifications = RxList<NotificationPayload>(List.of(notifications)) {
    _countUnread();
  }

  /// What [requestPermission] answers.
  bool grantsPermission;

  /// The device token that [registerDeviceToken] registers.
  String? token;

  /// What [canHandleNotification] answers.
  bool canHandle;

  /// While set, the actions throw it and change nothing, and [initForUser] puts
  /// it into [lastFailure], as a `NimvelloNotify` does with a failing server.
  NimvelloFailure? failure;

  void _fail() {
    if (failure case final failure?) throw failure;
  }

  @override
  final RxList<NotificationPayload> notifications;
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

  /// The `prompt` of each [initForUser] call.
  final initCalls = <bool>[];
  int fetches = 0;
  int disposals = 0;
  int abandons = 0;
  int forgets = 0;

  /// The local notifications that are shown, as [showLocal] got them.
  final shown = <LocalNotificationRecord>[];

  final _actions = LocalNotificationActivationBuffer();
  int _ids = 0;

  /// The user who showed or scheduled each local notification.
  final _owners = <String, Object?>{};
  bool _listening = false;

  AuthService? get _auth =>
      Get.isRegistered<AuthService>() ? Get.find<AuthService>() : null;

  /// The ids of the local notifications that are scheduled.
  final scheduled = <String>{};

  /// The notifications given to [handleTap].
  final tapped = <NotificationPayload>[];

  @override
  Future<void> initLocal() async => _listening = true;

  @override
  Future<void> initForUser({bool prompt = true}) async {
    await initLocal();
    initCalls.add(prompt);
    initialized.value = true;
    _countUnread();
    if (failure case final failure?) {
      lastFailure.value = NotificationFailure(
        NotificationOperation.fetch,
        failure,
      );
    } else if (prompt) {
      await requestPermission();
    }
  }

  @override
  Future<bool> requestPermission() async {
    _fail();
    permissionGranted.value = grantsPermission;
    // Before initForUser, initForUser registers the token itself.
    if (grantsPermission && initialized.value) await registerDeviceToken();
    return grantsPermission;
  }

  @override
  Future<void> registerDeviceToken() async {
    _fail();
    if (token?.isNotEmpty ?? false) pushToken.value = token;
  }

  @override
  Future<void> fetch() async {
    fetches++;
    _fail();
    _countUnread();
  }

  @override
  Future<void> markAsRead(String id) async =>
      _markRead((item) => item.id == id);

  @override
  Future<void> markAllAsRead() async => _markRead((_) => true);

  void _markRead(bool Function(NotificationPayload item) matches) {
    _fail();
    final now = DateTime.now();
    notifications.assignAll([
      for (final item in notifications)
        item.readAt == null && matches(item)
            ? item.copyWith(readAt: now)
            : item,
    ]);
    _countUnread();
  }

  @override
  Stream<LocalNotificationActivation> get localActions => _actions.stream
      .where((activation) => mayActOnLocal(activation, _auth))
      .map(withoutLocalOwner);

  /// A press of an action of a local notification. As with a `NimvelloNotify`,
  /// nothing arrives before [initLocal] or [initForUser], a press waits for the
  /// first listener and [disposeForUser] forgets it.
  ///
  /// It belongs to the user who showed or scheduled the notification with its
  /// id through this fake, and reaches only them. One that was never shown
  /// belongs to nobody, and arrives only while nobody is signed in.
  void pressAction(LocalNotificationActivation activation) {
    if (!_listening || activation.actionId == null) return;
    final owner = localOwnerOf(activation) ?? _owners[activation.id];
    _actions.add(
      activation.withPayload({
        ...activation.payload,
        localNotificationOwnerKey: ?owner,
      }),
      retain: true,
    );
  }

  /// [payload] as a device gives it back, which fails for what JSON can't hold.
  Map<String, dynamic> _stored(String id, Map<String, dynamic> payload) {
    final stored = Map<String, dynamic>.from(
      jsonDecode(jsonEncode(payload)) as Map,
    );
    final auth = _auth;
    _owners[id] = auth != null && auth.check && auth.userId != null
        ? auth.userId
        : stored[localNotificationOwnerKey];
    return stored;
  }

  @override
  Future<void> showLocal({
    String? id,
    required String title,
    required String body,
    Map<String, dynamic> payload = const {},
    List<LocalNotificationAction> actions = const [],
    bool silent = false,
  }) async {
    _fail();
    final recordId = id ?? 'fake-${_ids++}';
    final record = LocalNotificationRecord(
      id: recordId,
      title: title,
      body: body,
      payload: _stored(recordId, payload),
      actions: actions,
      silent: silent,
      createdAt: DateTime.now(),
    );
    shown
      ..removeWhere((other) => other.id == record.id)
      ..add(record);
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
    _fail();
    _stored(id, payload);
    scheduled.add(id);
    lastEvent.value = NotificationEvent(
      type: NotificationEventType.localScheduled,
      data: {'id': id, ...payload},
    );
  }

  @override
  Future<void> cancelLocal(String id) async {
    _fail();
    scheduled.remove(id);
    shown.removeWhere((record) => record.id == id);
  }

  @override
  Future<void> cancelAllLocal() async {
    _fail();
    scheduled.clear();
    shown.clear();
  }

  @override
  bool canHandleNotification(NotificationPayload notification) => canHandle;

  @override
  Future<void> handleTap(NotificationPayload notification) async {
    tapped.add(notification);
    lastEvent.value = NotificationEvent(
      type: NotificationEventType.tapped,
      notification: notification,
    );
    if (canHandleNotification(notification) && notification.id.isNotEmpty) {
      if (failure case final failure?) {
        lastFailure.value = NotificationFailure(
          NotificationOperation.markRead,
          failure,
        );
      } else {
        await markAsRead(notification.id);
      }
    }
  }

  @override
  Future<void> disposeForUser() async {
    disposals++;
    _clear();
  }

  @override
  void forgetUser() {
    forgets++;
    _clear();
  }

  void _clear() {
    lastFailure.value = null;
    _actions.clear();
    notifications.clear();
    unreadCount.value = 0;
    permissionGranted.value = false;
    initialized.value = false;
    pushToken.value = null;
    lastEvent.value = null;
  }

  @override
  void abandon() {
    abandons++;
    _actions.clear();
  }

  void _countUnread() {
    unreadCount.value = notifications
        .where((item) => item.readAt == null)
        .length;
  }
}
