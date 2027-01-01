import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nimvello/nimvello.dart';

import 'package:claude_clone/app/modules/account/edit_profile_controller.dart';
import 'package:claude_clone/app/modules/auth/demo_auth_driver.dart';
import 'package:claude_clone/app/modules/auth/login_controller.dart';

void main() {
  testWidgets('the demo login and profile edit use a real session', (
    tester,
  ) async {
    await tester.runAsync(
      () => Nimvello.testBoot(authDriver: DemoAuthDriver()),
    );
    addTearDown(Nimvello.reset);
    await tester.pumpWidget(const GetMaterialApp(home: SizedBox()));

    await tester.runAsync(() async {
      final login = Get.put(LoginController());
      login.emailController.text = 'ada@example.com';
      await login.login();
    });

    expect(Nimvello.auth.session, isA<SignedIn>());
    expect(Nimvello.auth.user?.name, 'Ada');

    await tester.runAsync(() async {
      final profile = Get.put(EditProfileController());
      profile.nameController.text = 'Ada Lovelace';
      await profile.save();
    });

    expect(Nimvello.auth.user?.name, 'Ada Lovelace');
    expect(Nimvello.auth.session, isA<SignedIn>());
  });
}
