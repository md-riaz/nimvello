import 'package:nimvello_core/nimvello_core.dart';

import 'permissions.dart';

/// In-memory [OsPermissions].
///
/// It is also a plugin, so that `NimvelloDesktop.osPermissions` returns it
/// without any desktop service:
///
/// ```dart
/// final os = FakeOsPermissions();
/// await Nimvello.testBoot(plugins: [os]);
/// ```
///
/// A test that registers `NimvelloDesktopPlugin` passes it as `osPermissions:`
/// instead.
class FakeOsPermissions extends NimvelloPlugin implements OsPermissions {
  FakeOsPermissions({
    Map<OsPermission, OsPermissionStatus>? statuses,
    Map<OsPermission, OsPermissionStatus>? requestOutcomes,
    this.supported = true,
    this.fails = false,
    this.openSettingsFails = false,
  }) : statuses = {
         for (final permission in OsPermission.values)
           permission:
               statuses?[permission] ?? OsPermissionStatus.notDetermined,
       },
       requestOutcomes = Map.of(requestOutcomes ?? const {});

  final Map<OsPermission, OsPermissionStatus> statuses;
  final Map<OsPermission, OsPermissionStatus> requestOutcomes;

  /// Set to `false` to simulate a platform without these permissions.
  bool supported;

  /// Set to `true` to make every call throw an [OsPermissionException].
  bool fails;

  /// Set to `true` to make only [openSettings] throw an
  /// [OsPermissionException], as when the settings don't open.
  bool openSettingsFails;

  final List<OsPermission> checkedPermissions = [];
  final List<OsPermission> requestedPermissions = [];
  final List<OsPermission> openedSettingsFor = [];

  @override
  String get name => 'fake_os_permissions';

  @override
  Future<void> register(NimvelloContext context) async =>
      context.put<OsPermissions>(this);

  @override
  Future<OsPermissionStatus> check(OsPermission permission) async {
    checkedPermissions.add(permission);
    _maybeFail(permission);
    if (!supported) return OsPermissionStatus.unsupported;
    return statuses[permission]!;
  }

  /// Answers from [requestOutcomes], else grants a permission that was not
  /// determined yet.
  @override
  Future<OsPermissionStatus> request(OsPermission permission) async {
    requestedPermissions.add(permission);
    _maybeFail(permission);
    if (!supported) return OsPermissionStatus.unsupported;
    var status = requestOutcomes[permission] ?? statuses[permission]!;
    if (status == OsPermissionStatus.notDetermined &&
        !requestOutcomes.containsKey(permission)) {
      status = OsPermissionStatus.granted;
    }
    return statuses[permission] = status;
  }

  @override
  Future<bool> openSettings(OsPermission permission) async {
    openedSettingsFor.add(permission);
    _maybeFail(permission);
    if (openSettingsFails) throw OsPermissionException(permission);
    return supported;
  }

  void _maybeFail(OsPermission permission) {
    if (fails) throw OsPermissionException(permission);
  }
}
