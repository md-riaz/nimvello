import '../local_notification_activation.dart';
import 'local_notification_adapter.dart';

/// A [LocalNotificationAdapter] that shows nothing and reports no tap, for an
/// app without local notifications. Tests use `FakeLocalNotificationAdapter` of
/// `package:nimvello_notifications/testing.dart`, which records the calls.
class NoopLocalNotificationAdapter
    implements LocalNotificationAdapter, LocalNotificationActivationSource {
  const NoopLocalNotificationAdapter();

  @override
  Stream<LocalNotificationActivation> get activations => const Stream.empty();

  @override
  Future<void> init() async {}

  @override
  Future<void> show({
    String? id,
    required String title,
    required String body,
    Map<String, dynamic> payload = const {},
    List<LocalNotificationAction> actions = const [],
    bool silent = false,
  }) async {}

  @override
  Future<void> schedule({
    required String id,
    required String title,
    required String body,
    required DateTime dateTime,
    Map<String, dynamic> payload = const {},
  }) async {}

  @override
  Future<void> cancel(String id) async {}

  @override
  Future<void> cancelAll() async {}
}
