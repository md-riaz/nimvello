import 'package:get/get.dart';

import 'package:nimvello_core/nimvello_core.dart';

/// A [PermissionService] that grants what a test gives it, whoever is signed in.
///
/// ```dart
/// final permission = FakePermissionService(permissions: ['users.view']);
/// await Nimvello.testBoot(permission: permission);
/// permission.roles.add('admin');
/// ```
class FakePermissionService implements PermissionService {
  FakePermissionService({
    Iterable<String> permissions = const [],
    Iterable<String> roles = const [],
  }) : permissions = RxSet<String>(Set.of(permissions)),
       roles = RxSet<String>(Set.of(roles));

  /// Change these to grant or take away; widgets in an `Obx` follow.
  final RxSet<String> permissions;
  final RxSet<String> roles;

  @override
  bool can(String permission) => permissions.contains(permission);

  @override
  bool cannot(String permission) => !can(permission);

  @override
  bool hasRole(String role) => roles.contains(role);

  @override
  bool hasAnyRole(Iterable<String> roles) => roles.any(hasRole);

  @override
  bool hasAllPermissions(Iterable<String> permissions) =>
      permissions.every(can);
}
