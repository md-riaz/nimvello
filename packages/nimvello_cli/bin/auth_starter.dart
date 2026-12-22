const authModule = '''import 'controllers/login_controller.dart';

class AuthModule {
  const AuthModule._();

  static LoginController loginController() => LoginController();
}
''';

/// The login controller of an app that starts on `AppRoutes.[startRoute]`.
String loginController(String startRoute) =>
    r'''import 'package:material_ui/material_ui.dart';
import 'package:nimvello/nimvello.dart';

import '../../../routes/app_routes.dart';

class LoginController extends NimvelloController {
  final emailController = TextEditingController();
  final passwordController = TextEditingController();

  Future<void> login(BuildContext context) async {
    // A guest who opened another route sees this page under that route's name.
    final asked = ModalRoute.of(context)?.settings;
    final expired = asked?.arguments;
    final (name, arguments) = expired is SessionExpired
        ? (expired.from, expired.arguments)
        : (asked?.name, asked?.arguments);
    final user = await run(
      () => Nimvello.auth.login({
        'email': emailController.text.trim(),
        'password': passwordController.text,
      }),
      successMessage: 'Welcome back',
    );

    if (user == null) return;
    // Clears the stack, so Back can't return to a login page.
    Nimvello.nav
        .offAll<void>(
          name == null || name == AppRoutes.login ? AppRoutes.{{startRoute}} : name,
          arguments: arguments,
        )
        ?.ignore();
  }

  void closeTextFields() {
    emailController.dispose();
    passwordController.dispose();
  }
}
'''
        .replaceAll('{{startRoute}}', startRoute);

const loginPage = r'''import 'package:material_ui/material_ui.dart';
import 'package:nimvello/nimvello.dart';

import '../controllers/login_controller.dart';

class LoginPage extends StatefulWidget {
  final LoginController controller;

  const LoginPage({required this.controller, super.key});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _formKey = GlobalKey<FormState>();

  @override
  void dispose() {
    widget.controller.closeTextFields();
    super.dispose();
  }

  void _submit() {
    if (widget.controller.loading.value) return;
    if (_formKey.currentState?.validate() ?? false) {
      widget.controller.login(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final expired = ModalRoute.of(context)?.settings.arguments is SessionExpired;
    return Scaffold(
      appBar: AppBar(title: const Text('Sign in')),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: AutofillGroup(
                  child: Form(
                    key: _formKey,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        Text('Welcome back', style: Theme.of(context).textTheme.headlineSmall),
                        if (expired) ...[
                          const SizedBox(height: 8),
                          const Text('Your session has ended. Sign in again to continue.'),
                        ],
                        const SizedBox(height: 24),
                        TextFormField(
                          controller: widget.controller.emailController,
                          decoration: const InputDecoration(labelText: 'Email'),
                          keyboardType: TextInputType.emailAddress,
                          textInputAction: TextInputAction.next,
                          autofillHints: const [AutofillHints.email],
                          validator: (value) => value == null || value.trim().isEmpty ? 'Email is required' : null,
                        ),
                        const SizedBox(height: 16),
                        TextFormField(
                          controller: widget.controller.passwordController,
                          decoration: const InputDecoration(labelText: 'Password'),
                          obscureText: true,
                          autofillHints: const [AutofillHints.password],
                          onFieldSubmitted: (_) => _submit(),
                          validator: (value) => value == null || value.isEmpty ? 'Password is required' : null,
                        ),
                        const SizedBox(height: 24),
                        Obx(
                          () => FilledButton(
                            onPressed: widget.controller.loading.value ? null : _submit,
                            child: const Text('Login'),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
''';

const logoutButton = '''import 'package:material_ui/material_ui.dart';
import 'package:nimvello/nimvello.dart';

/// Ends the session and returns to the login page. Put it in any app bar.
class LogoutButton extends StatelessWidget {
  const LogoutButton({super.key});

  @override
  Widget build(BuildContext context) => const IconButton(
    tooltip: 'Log out',
    icon: Icon(Icons.logout),
    onPressed: Nimvello.logout,
  );
}
''';

/// A test of the guest and logout flow for the app widget [app] of [package].
String authFlowTest(String package, String app) =>
    '''import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello/nimvello.dart';
import 'package:$package/app/modules/auth/pages/login_page.dart';
import 'package:$package/main.dart';

void main() {
  setUp(() async => Nimvello.testBoot());
  tearDown(() async => Nimvello.reset());

  // The first page may still be loading, so this doesn't wait for a spinner.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('a guest starts on the login page', (tester) async {
    await tester.pumpWidget(const $app());
    await settle(tester);
    expect(find.byType(LoginPage), findsOneWidget);
  });

  testWidgets('logging out returns to the login page', (tester) async {
    Nimvello.actingAs(const AuthUser(id: 1, name: 'Ada Lovelace'));
    await tester.pumpWidget(const $app());
    await settle(tester);
    expect(find.byType(LoginPage), findsNothing);

    unawaited(Nimvello.logout());
    await settle(tester);
    expect(find.byType(LoginPage), findsOneWidget);
    expect(Nimvello.auth.check, isFalse);
  });
}
''';
