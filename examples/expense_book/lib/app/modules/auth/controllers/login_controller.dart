import 'package:material_ui/material_ui.dart';
import 'package:nimvello/nimvello.dart';

import '../../../routes/app_routes.dart';

class LoginController extends NimvelloFormController {
  final emailController = TextEditingController();
  final passwordController = TextEditingController();

  Future<void> login(BuildContext context) async {
    // A guest who opened another route sees this page under that route's name.
    final asked = ModalRoute.of(context)?.settings;
    final (name, arguments) = switch (asked?.arguments) {
      SessionExpired(:final from) => (from, null),
      final arguments => (asked?.name, arguments),
    };
    final result = await run(
      () => Nimvello.auth.login({
        'email': emailController.text.trim(),
        'password': passwordController.text,
      }),
      successMessage: 'auth.welcome_back'.trans(),
    );

    if (result is Failed) return;
    // Clears the stack, so Back can't return to a login page.
    Nimvello.nav
        .offAll<void>(
          name == null || name == AppRoutes.login ? AppRoutes.dashboard : name,
          arguments: arguments,
        )
        ?.ignore();
  }

  void closeTextFields() {
    emailController.dispose();
    passwordController.dispose();
  }
}
