// Copied by tool/generated_app_smoke.sh into the app it generates, to check
// the routing that `nimvello new` and `nimvello make:auth` wire there.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello/nimvello.dart';
import 'package:smoke_app/app/modules/auth/pages/login_page.dart';
import 'package:smoke_app/main.dart';

void main() {
  setUp(() async => Nimvello.testBoot());
  tearDown(() async => Nimvello.reset());

  // A page may still be loading, so this doesn't wait for a spinner.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> start(WidgetTester tester, {bool signedIn = true}) async {
    if (signedIn) {
      Nimvello.actingAs(const AuthUser(id: 1, name: 'Ada Lovelace'));
    }
    await tester.pumpWidget(const SmokeAppApp());
    await settle(tester);
  }

  testWidgets('Get knows the route and its arguments', (tester) async {
    await start(tester);
    expect(Get.currentRoute, '/dashboard');

    unawaited(Nimvello.nav.to<void>('/elsewhere', arguments: 7));
    await settle(tester);
    expect(Get.currentRoute, '/elsewhere');
    expect(Get.arguments, 7);

    Nimvello.nav.back<void>();
    await settle(tester);
    expect(Get.currentRoute, '/dashboard');
    expect(Get.arguments, isNull);
  });

  testWidgets('the open route is not pushed again', (tester) async {
    await start(tester);
    unawaited(Nimvello.nav.to<void>('/elsewhere'));
    await settle(tester);

    expect(Nimvello.nav.to<void>('/elsewhere'), isNull);
    expect(Nimvello.nav.off<void>('/elsewhere'), isNull);
    await settle(tester);

    // One step back leaves it, so it was on the stack once.
    Nimvello.nav.back<void>();
    await settle(tester);
    expect(Get.currentRoute, '/dashboard');
  });

  testWidgets('a guest sees the login page on every route', (tester) async {
    await start(tester, signedIn: false);
    expect(find.byType(LoginPage), findsOneWidget);

    unawaited(Nimvello.nav.to<void>('/elsewhere', arguments: 7));
    await settle(tester);
    expect(find.byType(LoginPage), findsOneWidget);
    expect(find.text('/elsewhere'), findsNothing);
    // The login page stands in for the route, which keeps its name.
    expect(Get.currentRoute, '/elsewhere');
    expect(Get.arguments, 7);
  });

  testWidgets('logging out leaves only the login page', (tester) async {
    await start(tester);
    unawaited(Nimvello.nav.to<void>('/elsewhere', arguments: 7));
    await settle(tester);

    unawaited(Nimvello.logout());
    await settle(tester);
    expect(find.byType(LoginPage), findsOneWidget);
    expect(Get.currentRoute, '/login');
    expect(Get.arguments, isNull);
    expect(Get.key.currentState!.canPop(), isFalse);
  });
}
