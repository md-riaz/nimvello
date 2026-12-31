import 'package:nimvello_auth/nimvello_auth.dart';
import 'package:nimvello_notifications/nimvello_notifications.dart';

// The rule of who owns a local notification, shared by NimvelloNotify and
// FakeNotificationService so that the fake is not more lenient.

/// The payload key that names the user a local notification belongs to.
const localNotificationOwnerKey = 'nimvello_user';

/// The user who showed the notification, `null` when it was shown signed out or
/// by an earlier version.
String? localOwnerOf(LocalNotificationActivation activation) =>
    activation.payload[localNotificationOwnerKey]?.toString();

/// Whether the current session may act on [activation]: its own user's, or
/// signed out one that belongs to nobody. A signed-in user without an id can't
/// be told apart, so gets none.
bool mayActOnLocal(LocalNotificationActivation activation, AuthService? auth) {
  final owner = localOwnerOf(activation);
  if (auth == null || !auth.check) return owner == null;
  return auth.userId != null && owner == auth.userId;
}

/// [activation] with the payload as the app gave it.
LocalNotificationActivation withoutLocalOwner(
  LocalNotificationActivation activation,
) => activation.withPayload(
  Map<String, dynamic>.of(activation.payload)
    ..remove(localNotificationOwnerKey),
);
