/// A sign-in was refused because what the app keeps of the stored user, who is
/// somebody else, could not all be ended. That user stays stored, so the next
/// sign-in tries again.
final class UserTeardownException implements Exception {
  const UserTeardownException(this.causes);

  /// What failed, such as what a logout hook threw.
  final List<Object> causes;

  @override
  String toString() =>
      'The data of the previous user could not be removed: ${causes.join('; ')}';
}
