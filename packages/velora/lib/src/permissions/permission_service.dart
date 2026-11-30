import 'package:get/get.dart';

import 'package:velora_auth/velora_auth.dart';

class PermissionService extends GetxService {
  final AuthService auth;
  final bool Function(VeloraUser user, String permission)? _resolver;

  PermissionService({
    required this.auth,
    bool Function(VeloraUser user, String permission)? permissionResolver,
  }) : _resolver = permissionResolver;

  /// Returns true if the current user may perform [permission].
  ///
  /// Uses [VeloraAuthConfig.permissionResolver] when configured; otherwise
  /// checks whether [permission] appears in [VeloraUser.permissions].
  bool can(String permission) {
    final user = auth.currentUser.value;
    if (user == null) return false;
    final resolver = _resolver;
    if (resolver != null) return resolver(user, permission);
    return user.permissions.contains(permission);
  }

  bool cannot(String permission) => !can(permission);

  bool hasRole(String role) =>
      auth.currentUser.value?.roles.contains(role) ?? false;

  bool hasAnyRole(Iterable<String> roles) => roles.any(hasRole);

  bool hasAllPermissions(Iterable<String> permissions) =>
      permissions.every(can);
}
