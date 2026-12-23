import 'controllers/login_controller.dart';

class AuthModule {
  const AuthModule._();

  static LoginController loginController() => LoginController();
}
