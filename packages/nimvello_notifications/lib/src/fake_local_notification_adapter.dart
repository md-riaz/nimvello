import 'dart:convert';

import 'adapters/local_notification_adapter.dart';
import 'local_notification_activation.dart';

/// A [LocalNotificationAdapter] that only records, in [shown] and [scheduled].
/// A test taps with [simulateActivation] and [simulateLaunch].
class FakeLocalNotificationAdapter
    implements LocalNotificationAdapter, LocalNotificationActivationSource {
  final List<LocalNotificationRecord> shown = <LocalNotificationRecord>[];
  final Map<String, LocalNotificationRecord> scheduled =
      <String, LocalNotificationRecord>{};
  bool initialized = false;

  final _activations = LocalNotificationActivationBuffer();
  LocalNotificationActivation? _launch;
  int _ids = 0;

  @override
  Stream<LocalNotificationActivation> get activations => _activations.stream;

  @override
  Future<void> init() async {
    initialized = true;
    if (_launch case final launch?) {
      _launch = null;
      _activations.add(launch, retain: true);
    }
  }

  /// A tap while the app runs. As on a device, nothing arrives before [init]
  /// or without a listener.
  void simulateActivation(LocalNotificationActivation activation) {
    if (initialized) _activations.add(activation);
  }

  /// The tap that launched the app: [init] delivers it, also to a listener
  /// that comes later. Call it before [init].
  void simulateLaunch(LocalNotificationActivation activation) {
    _launch = activation;
  }

  @override
  Future<void> show({
    String? id,
    required String title,
    required String body,
    Map<String, dynamic> payload = const {},
    List<LocalNotificationAction> actions = const [],
    bool silent = false,
  }) async {
    final record = LocalNotificationRecord(
      id: id ?? 'fake-${_ids++}',
      title: title,
      body: body,
      payload: _copy(payload),
      actions: List.of(actions),
      silent: silent,
      createdAt: DateTime.now(),
    );
    shown
      ..removeWhere((other) => other.id == record.id)
      ..add(record);
  }

  @override
  Future<void> schedule({
    required String id,
    required String title,
    required String body,
    required DateTime dateTime,
    Map<String, dynamic> payload = const {},
  }) async {
    scheduled[id] = LocalNotificationRecord(
      id: id,
      title: title,
      body: body,
      payload: _copy(payload),
      scheduledAt: dateTime,
      createdAt: DateTime.now(),
    );
  }

  @override
  Future<void> cancel(String id) async {
    scheduled.remove(id);
    shown.removeWhere((record) => record.id == id);
  }

  @override
  Future<void> cancelAll() async {
    scheduled.clear();
    shown.clear();
  }

  /// A device stores the payload as JSON, so what that cannot hold fails here
  /// too.
  Map<String, dynamic> _copy(Map<String, dynamic> payload) =>
      Map<String, dynamic>.from(jsonDecode(jsonEncode(payload)) as Map);
}
