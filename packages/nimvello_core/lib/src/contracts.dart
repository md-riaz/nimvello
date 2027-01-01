// What a package needs to ask the app, without depending on the umbrella.

/// What the current user may do: the roles and permission strings the server
/// gave them. A check never fails; without a user it answers `false`. UI
/// gating only, the backend still enforces access.
///
/// Reads are observable, so an `Obx` that calls them rebuilds when the answer
/// may have changed.
///
/// Permissions of the operating system, such as the microphone, are not these;
/// on desktop see `NimvelloDesktop.osPermissions` of `nimvello_desktop`.
abstract interface class PermissionService {
  bool can(String permission);

  bool cannot(String permission);

  bool hasRole(String role);

  bool hasAnyRole(Iterable<String> roles);

  bool hasAllPermissions(Iterable<String> permissions);
}

/// Whether a feature is on. `Nimvello.feature` is one.
abstract interface class FeatureCheck {
  bool enabled(String featureId);
}
