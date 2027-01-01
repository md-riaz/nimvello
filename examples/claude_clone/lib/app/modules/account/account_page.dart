import 'package:nimvello_flutter_ui/nimvello_flutter_ui.dart';
import 'package:nimvello/nimvello.dart';

import '../../../resources/theme/claude_colors.dart';
import '../../routes/app_routes.dart';
import 'account_controller.dart';

class AccountPage extends GetView<AccountController> {
  const AccountPage({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new, size: 20),
          onPressed: () => Nimvello.nav.back(),
        ),
        title: const Text('Account'),
      ),
      body: ListView(
        children: [
          // ----------------------------------------------------------------
          // Profile card
          // ----------------------------------------------------------------
          _ProfileCard(
            controller: controller,
            scheme: scheme,
            textTheme: textTheme,
          ),

          // ----------------------------------------------------------------
          // Session state
          // ----------------------------------------------------------------
          _SectionHeader(label: 'Session', textTheme: textTheme),
          _SessionSection(
            controller: controller,
            scheme: scheme,
            textTheme: textTheme,
          ),

          // ----------------------------------------------------------------
          // Admin-only section (permission role check)
          // ----------------------------------------------------------------
          Obx(
            () => Nimvello.permission.hasRole('admin')
                ? _AdminSection(scheme: scheme, textTheme: textTheme)
                : const SizedBox.shrink(),
          ),

          // ----------------------------------------------------------------
          // Auth API patterns
          // ----------------------------------------------------------------
          _SectionHeader(label: 'SDK Patterns', textTheme: textTheme),
          _SdkPatternsSection(scheme: scheme, textTheme: textTheme),

          // ----------------------------------------------------------------
          // Actions
          // ----------------------------------------------------------------
          _SectionHeader(label: 'Actions', textTheme: textTheme),
          ListTile(
            leading: const Icon(Icons.edit_outlined),
            title: const Text('Edit profile'),
            subtitle: const Text('Demonstrates NimvelloFormController'),
            onTap: () => Nimvello.nav.to(AppRoutes.editProfile),
          ),
          ListTile(
            leading: const Icon(Icons.logout),
            title: const Text('Sign out'),
            onTap: controller.signOut,
          ),

          SizedBox(height: DesignTokens.of(context).spacingXl * 1.25),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Profile card
// ---------------------------------------------------------------------------

class _ProfileCard extends StatelessWidget {
  final AccountController controller;
  final ColorScheme scheme;
  final TextTheme textTheme;

  const _ProfileCard({
    required this.controller,
    required this.scheme,
    required this.textTheme,
  });

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final authUser = controller.currentUser;
      final typedUser = authUser is AuthUser ? authUser : null;
      final name = typedUser?.name ?? AccountController.mockUser.name;
      final email = typedUser?.email ?? AccountController.mockUser.email;
      final plan = controller.isAuthenticated
          ? 'Pro'
          : AccountController.mockUser.plan;
      return _ProfileCardContent(
        name: name,
        email: email,
        plan: plan,
        scheme: scheme,
        textTheme: textTheme,
      );
    });
  }
}

class _ProfileCardContent extends StatelessWidget {
  final String name;
  final String email;
  final String plan;
  final ColorScheme scheme;
  final TextTheme textTheme;

  const _ProfileCardContent({
    required this.name,
    required this.email,
    required this.plan,
    required this.scheme,
    required this.textTheme,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: EdgeInsets.all(DesignTokens.of(context).spacingMd),
      padding: EdgeInsets.all(DesignTokens.of(context).spacingMd * 1.25),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Row(
        children: [
          // Avatar
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              color: ClaudeColors.primary,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Center(
              child: Text(
                name.isNotEmpty ? name.substring(0, 1).toUpperCase() : '?',
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onPrimary,
                  fontSize: 26,
                  fontWeight: FontWeight.w700,
                  height: 1,
                ),
              ),
            ),
          ),
          SizedBox(width: DesignTokens.of(context).spacingMd),
          // Info
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  style: textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                SizedBox(height: DesignTokens.of(context).spacingXs * 0.5),
                Text(
                  email,
                  style: textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                SizedBox(height: DesignTokens.of(context).spacingXs * 1.5),
                _PlanBadge(plan: plan),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PlanBadge extends StatelessWidget {
  final String plan;
  const _PlanBadge({required this.plan});

  @override
  Widget build(BuildContext context) {
    final isPro = plan.toLowerCase() == 'pro';
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: DesignTokens.of(context).spacingSm,
        vertical: DesignTokens.of(context).spacingXs * 0.75,
      ),
      decoration: BoxDecoration(
        color: isPro
            ? ClaudeColors.primary.withAlpha(26)
            : Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: isPro
              ? ClaudeColors.primary.withAlpha(77)
              : Theme.of(context).colorScheme.outlineVariant,
        ),
      ),
      child: Text(
        plan,
        style: TextStyle(
          color: isPro
              ? ClaudeColors.primary
              : Theme.of(context).colorScheme.onSurfaceVariant,
          fontSize: 11,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.3,
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Session section
// ---------------------------------------------------------------------------

class _SessionSection extends StatelessWidget {
  final AccountController controller;
  final ColorScheme scheme;
  final TextTheme textTheme;

  const _SessionSection({
    required this.controller,
    required this.scheme,
    required this.textTheme,
  });

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final isAuth = controller.isAuthenticated;
      final stateLabel = isAuth ? 'Authenticated' : 'Guest (demo mode)';
      final stateColor = isAuth
          ? StatusColors.of(context).success.color
          : scheme.onSurfaceVariant;

      return Column(
        children: [
          ListTile(
            title: Text('Auth state', style: textTheme.bodyMedium),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: stateColor,
                    shape: BoxShape.circle,
                  ),
                ),
                SizedBox(width: DesignTokens.of(context).spacingXs * 1.5),
                Text(
                  stateLabel,
                  style: textTheme.bodySmall?.copyWith(color: stateColor),
                ),
              ],
            ),
          ),
          ListTile(
            title: Text('User object', style: textTheme.bodyMedium),
            trailing: Text(
              controller.currentUser != null ? 'AuthUser' : 'null',
              style: textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
          if (!isAuth)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Container(
                width: double.infinity,
                padding: EdgeInsets.all(
                  DesignTokens.of(context).spacingSm * 1.5,
                ),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: scheme.outlineVariant),
                ),
                child: Text(
                  'No active session — profile data above is mock. '
                  'Call Nimvello.login() to authenticate and populate Nimvello.auth.user.',
                  style: textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
        ],
      );
    });
  }
}

// ---------------------------------------------------------------------------
// SDK patterns section
// ---------------------------------------------------------------------------

class _SdkPatternsSection extends StatelessWidget {
  final ColorScheme scheme;
  final TextTheme textTheme;

  const _SdkPatternsSection({required this.scheme, required this.textTheme});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _CodeCard(
          title: 'Login',
          code:
              'await Nimvello.login({\n'
              "  'email': email,\n"
              "  'password': password,\n"
              '});',
          scheme: scheme,
          textTheme: textTheme,
        ),
        _CodeCard(
          title: 'Access current user',
          code:
              'final user = Nimvello.user;\n'
              '// or cast to your model:\n'
              'final appUser = Nimvello.userAs<AppUser>();',
          scheme: scheme,
          textTheme: textTheme,
        ),
        _CodeCard(
          title: 'Guard routes',
          code:
              'GetPage(\n'
              "  name: '/home',\n"
              '  page: () => HomePage(),\n'
              '  middlewares: Nimvello.authOnly,\n'
              ')',
          scheme: scheme,
          textTheme: textTheme,
        ),
        _CodeCard(
          title: 'React to auth state',
          code:
              'Obx(() {\n'
              '  if (!Nimvello.auth.isAuthenticated.value)\n'
              '    return LoginPrompt();\n'
              '  return ProfileBody();\n'
              '})',
          scheme: scheme,
          textTheme: textTheme,
        ),
        _CodeCard(
          title: 'Custom user model',
          code:
              'class AppUser implements Authenticatable {\n'
              '  // your fields ...\n'
              '  static AppUser fromJson(Map<String, dynamic> j) => ...;\n'
              '}\n\n'
              '// Configure in AuthConfig:\n'
              'AuthConfig(userParser: AppUser.fromJson)',
          scheme: scheme,
          textTheme: textTheme,
        ),
        _CodeCard(
          title: 'Permission-gated UI (Can / RoleOnly)',
          code:
              '// Hide a widget unless the user has a permission:\n'
              'Can(\n'
              "  permission: 'users.manage',\n"
              '  child: DeleteButton(),\n'
              ')\n\n'
              '// Or restrict by role:\n'
              "RoleOnly(role: 'admin', child: AdminPanel())",
          scheme: scheme,
          textTheme: textTheme,
        ),
        _CodeCard(
          title: 'Form validation (NimvelloFormController)',
          code:
              'class ProfileController extends NimvelloFormController {\n'
              '  Future<void> save() async {\n'
              '    // Server returns field-level errors:\n'
              "    setErrors({'email': ['Already taken']});\n"
              "    final msg = firstError('email'); // 'Already taken'\n"
              '  }\n'
              '}',
          scheme: scheme,
          textTheme: textTheme,
        ),
        _CodeCard(
          title: 'Repository pattern',
          code:
              'class UserRepository {\n'
              '  final NimvelloHttp http;\n'
              '  UserRepository(this.http);\n\n'
              '  Future<List<User>> index() =>\n'
              "    http.get('/users').then((r) =>\n"
              '      r.asList().map(User.fromJson).toList());\n'
              '}',
          scheme: scheme,
          textTheme: textTheme,
        ),
        _CodeCard(
          title: 'Logout coordinator',
          code:
              '// A hook clears what the app keeps of the user.\n'
              'Get.find<LifecycleRegistry>().register(\n'
              "  LogoutHook(id: 'drafts', onBeforeLogout: drafts.clear),\n"
              ');\n\n'
              '// Ends the session and runs the hooks.\n'
              'final result = await Nimvello.logout();',
          scheme: scheme,
          textTheme: textTheme,
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Admin-only section (RoleOnly widget demo)
// ---------------------------------------------------------------------------

class _AdminSection extends StatelessWidget {
  final ColorScheme scheme;
  final TextTheme textTheme;

  const _AdminSection({required this.scheme, required this.textTheme});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionHeader(label: 'Admin', textTheme: textTheme),
        Container(
          margin: EdgeInsets.symmetric(
            horizontal: DesignTokens.of(context).spacingMd,
          ),
          padding: EdgeInsets.all(DesignTokens.of(context).spacingSm * 1.75),
          decoration: BoxDecoration(
            color: scheme.errorContainer.withAlpha(60),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: scheme.error.withAlpha(60)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.admin_panel_settings_outlined,
                    size: 18,
                    color: scheme.error,
                  ),
                  SizedBox(width: DesignTokens.of(context).spacingSm),
                  Text(
                    'Admin panel',
                    style: textTheme.titleSmall?.copyWith(
                      color: scheme.error,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
              SizedBox(height: DesignTokens.of(context).spacingSm),
              Text(
                'This section is visible only to users with the admin role. '
                'It is rendered via RoleOnly(role: \'admin\', …) — '
                'non-admin users see nothing here. Log out and sign in '
                'without the Admin role toggle to confirm.',
                style: textTheme.bodySmall?.copyWith(
                  color: scheme.onErrorContainer,
                ),
              ),
              SizedBox(height: DesignTokens.of(context).spacingSm * 1.5),
              Obx(
                () => Nimvello.permission.can('users.manage')
                    ? _AdminAction(
                        icon: Icons.people_outline,
                        label: 'Manage users',
                        description: 'Visible via Nimvello.permission.can(\'users.manage\')',
                        scheme: scheme,
                        textTheme: textTheme,
                      )
                    : const SizedBox.shrink(),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _AdminAction extends StatelessWidget {
  final IconData icon;
  final String label;
  final String description;
  final ColorScheme scheme;
  final TextTheme textTheme;

  const _AdminAction({
    required this.icon,
    required this.label,
    required this.description,
    required this.scheme,
    required this.textTheme,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          padding: EdgeInsets.all(DesignTokens.of(context).spacingSm),
          decoration: BoxDecoration(
            color: scheme.surface,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: scheme.outlineVariant),
          ),
          child: Icon(icon, size: 16, color: scheme.onSurface),
        ),
        SizedBox(width: DesignTokens.of(context).spacingSm * 1.25),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: textTheme.bodySmall?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(
                description,
                style: textTheme.labelSmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                  fontFamily: 'monospace',
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _CodeCard extends StatelessWidget {
  final String title;
  final String code;
  final ColorScheme scheme;
  final TextTheme textTheme;

  const _CodeCard({
    required this.title,
    required this.code,
    required this.scheme,
    required this.textTheme,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
              fontWeight: FontWeight.w600,
            ),
          ),
          SizedBox(height: DesignTokens.of(context).spacingXs),
          Container(
            width: double.infinity,
            padding: EdgeInsets.all(DesignTokens.of(context).spacingSm * 1.5),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(10),
            ),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Text(
                code,
                style: textTheme.bodySmall?.copyWith(
                  fontFamily: 'monospace',
                  height: 1.5,
                  color: scheme.onSurface,
                ),
              ),
            ),
          ),
          SizedBox(height: DesignTokens.of(context).spacingSm),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Section header
// ---------------------------------------------------------------------------

class _SectionHeader extends StatelessWidget {
  final String label;
  final TextTheme textTheme;
  const _SectionHeader({required this.label, required this.textTheme});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 24, 16, 8),
      child: Text(
        label.toUpperCase(),
        style: textTheme.labelSmall?.copyWith(
          color: scheme.onSurfaceVariant,
          letterSpacing: 0.8,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
