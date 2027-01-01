import 'dart:convert';

import 'package:nimvello_core/nimvello_core.dart';
import 'package:nimvello_notifications/nimvello_notifications.dart';

import 'flutter_local_notifications_client.dart';
import 'local_notifications_client.dart';

/// A [LocalNotificationAdapter] backed by `flutter_local_notifications`,
/// installed with
/// `Nimvello.boot(plugins: [NimvelloNotificationsPlugin(), LocalNotificationsAdapter()])`.
///
/// `flutter_local_notifications` requires integer notification ids. This
/// adapter derives one from the string id with a stable 32-bit FNV-1a hash
/// ([_hashId]), without any in-memory registry, so showing a string id again
/// replaces the notification and [cancel] works also after an app restart. The
/// string id travels with the payload, under a reserved key, so an activation
/// reports it. [show] without an id makes up a new one.
///
/// All plugin-specific concerns (notification channels, Darwin settings,
/// timezone conversion, ...) live in [LocalNotificationsClient]
/// implementations, not here -- this class only ever touches plain ints,
/// strings and [DateTime]s, which keeps it trivially testable with a fake
/// client (see `test/nimvello_local_notifications_test.dart`).
class LocalNotificationsAdapter extends NimvelloPlugin
    implements
        LocalNotificationAdapter,
        LocalNotificationActivationSource,
        LocalNotificationPermissionRequester {
  LocalNotificationsAdapter({LocalNotificationsClient? client})
    : _client = client ?? FlutterLocalNotificationsClient();

  final LocalNotificationsClient _client;

  @override
  String get name => 'nimvello_local_notifications';

  /// `Nimvello.boot()` uses a plugin that is a [LocalNotificationAdapter] as
  /// the app's local adapter, so there is nothing else to register.
  @override
  Future<void> register(NimvelloContext context) async {}

  /// The payload key that holds the string id.
  static const _idKey = 'nimvello_id';

  /// The key of earlier versions, still on notifications they showed.
  static const _legacyIdKey = 'veloraId';

  int _shows = 0;

  /// An id that no other run of the app has used.
  String _newId() =>
      'nimvello-${DateTime.now().microsecondsSinceEpoch}-${_shows++}';

  /// Deterministically hashes [id] to a positive 32-bit int using FNV-1a.
  ///
  /// This is stable across app executions (unlike [String.hashCode], which
  /// Dart does not guarantee is stable across isolates/runs), so the same
  /// string id always maps to the same notification id -- including after
  /// an app restart.
  int _hashId(String id) {
    var hash = 0x811c9dc5;
    for (final codeUnit in id.codeUnits) {
      hash ^= codeUnit;
      hash = (hash * 0x01000193) & 0xFFFFFFFF;
    }
    return hash & 0x7FFFFFFF;
  }

  final _activations = LocalNotificationActivationBuffer();

  /// Set by the first [init], the only one that can tell what launched the app.
  /// The client is asked again at later ones, such as at the next login, and
  /// Windows then reports the last press made while the app ran.
  bool _launchRead = false;

  @override
  Stream<LocalNotificationActivation> get activations => _activations.stream;

  @override
  Future<void> init() async {
    final client = _client;
    if (client is! LocalNotificationsStartupClient) {
      return client.initialize(onActivation: _onActivation);
    }
    await client.initializeWithStartup(
      onActivation: _onActivation,
      onStartupActivation:
          ({
            required int id,
            String? actionId,
            String? input,
            String? payload,
            Map<String, dynamic> data = const {},
          }) {
            if (_launchRead) return;
            _launchRead = true;
            _onActivation(
              id: id,
              actionId: actionId,
              input: input,
              payload: payload,
              data: data,
              launch: true,
            );
          },
    );
    _launchRead = true;
  }

  void _onActivation({
    required int id,
    String? actionId,
    String? input,
    String? payload,
    Map<String, dynamic> data = const {},
    bool launch = false,
  }) {
    final map = _decodePayload(payload);
    final stringId = map.remove(_idKey) ?? map.remove(_legacyIdKey) ?? id;
    _activations.add(
      LocalNotificationActivation(
        id: stringId.toString(),
        actionId: actionId,
        input: input,
        payload: map,
        data: data,
      ),
      retain: launch,
    );
  }

  Map<String, dynamic> _decodePayload(String? payload) {
    if (payload == null || payload.isEmpty) return {};
    try {
      return Map<String, dynamic>.from(jsonDecode(payload) as Map);
    } on Object {
      return {};
    }
  }

  @override
  Future<bool> requestPermission() async {
    final client = _client;
    return client is LocalNotificationsPermissionClient
        ? client.requestPermission()
        : false;
  }

  @override
  Future<void> show({
    String? id,
    required String title,
    required String body,
    Map<String, dynamic> payload = const {},
    List<LocalNotificationAction> actions = const [],
    bool silent = false,
  }) {
    final stringId = id ?? _newId();
    return _client.show(
      _hashId(stringId),
      title,
      body,
      payload: _encodePayload(stringId, payload),
      actions: [
        for (final action in actions)
          {
            'id': action.id,
            'label': action.label,
            'textInputPlaceholder': action.textInputPlaceholder,
          },
      ],
      silent: silent,
    );
  }

  @override
  Future<void> schedule({
    required String id,
    required String title,
    required String body,
    required DateTime dateTime,
    Map<String, dynamic> payload = const {},
  }) {
    return _client.zonedSchedule(
      _hashId(id),
      title,
      body,
      dateTime,
      payload: _encodePayload(id, payload),
    );
  }

  @override
  Future<void> cancel(String id) {
    return _client.cancel(_hashId(id));
  }

  @override
  Future<void> cancelAll() {
    return _client.cancelAll();
  }

  /// `flutter_local_notifications` carries the payload as a single opaque
  /// `String?`.
  String _encodePayload(String id, Map<String, dynamic> payload) =>
      jsonEncode({...payload, _idKey: id});
}
