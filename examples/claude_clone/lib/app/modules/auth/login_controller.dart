import 'package:material_ui/material_ui.dart';
import 'package:nimvello/nimvello.dart';

import '../../routes/app_routes.dart';
import '../settings/settings_controller.dart';

/// Demonstrates the Nimvello auth flow with a mock (no real backend).
///
/// In production, replace [_mockLogin] with [Nimvello.login(credentials)].
/// Feature flags toggled here persist for the session and are visible on
/// the Settings page.
class LoginController extends NimvelloController {
  final emailController = TextEditingController();
  final passwordController = TextEditingController();

  /// When true, the mock login grants the [admin] role and admin permissions.
  /// This enables the [RoleOnly] and [Can] widgets on the Account page.
  final loginAsAdmin = false.obs;

  @override
  void onClose() {
    emailController.dispose();
    passwordController.dispose();
    super.onClose();
  }

  bool featureEnabled(String id) => Nimvello.feature.enabled(id);

  void toggleFeature(String id) {
    if (Nimvello.feature.enabled(id)) {
      Nimvello.feature.disable(id);
    } else {
      Nimvello.feature.enable(id);
    }
  }

  Future<void> login() async {
    final email = emailController.text.trim();
    if (email.isEmpty) {
      Nimvello.feedback.error('Enter an email to continue');
      return;
    }
    await run(() => _mockLogin(email));
    if (error.value.isNotEmpty) return;
    Nimvello.nav.offAll(AppRoutes.home);
  }

  Future<void> _mockLogin(String email) async {
    // Simulate network latency so the loading state is exercised.
    await Future<void>.delayed(const Duration(milliseconds: 700));
    final name = email.contains('@') ? email.split('@').first : email;
    final enabledFeatures = SettingsController.demoFeatures
        .where((f) => Nimvello.feature.enabled(f.id))
        .map((f) => f.id)
        .toList();
    final isAdmin = loginAsAdmin.value;
    Nimvello.auth.currentUser.value = AuthUser(
      id: 1,
      name: _capitalise(name),
      email: email,
      roles: isAdmin ? const ['user', 'admin'] : const ['user'],
      permissions: isAdmin
          ? const ['admin.view', 'users.manage', 'notifications.view']
          : const ['notifications.view'],
      features: enabledFeatures,
    );
    Nimvello.auth.state.value = SessionState.authenticated;
  }

  static String _capitalise(String s) =>
      s.isEmpty ? s : '${s[0].toUpperCase()}${s.substring(1)}';
}
