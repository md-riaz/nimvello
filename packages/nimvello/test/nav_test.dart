import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello/nimvello.dart';
import 'package:nimvello/testing.dart';

void main() {
  tearDown(Nimvello.reset);

  testWidgets('pages open, answer and close by name', (tester) async {
    await Nimvello.testBoot();
    await tester.pumpWidget(
      GetMaterialApp(
        getPages: [
          GetPage(name: '/', page: () => const Text('home')),
          GetPage(name: '/posts/:id', page: () => const Text('post')),
          GetPage(name: '/login', page: () => const Text('login')),
        ],
      ),
    );

    String? result;
    unawaited(
      Nimvello.nav
          .to<String>('/posts/7?tab=a', arguments: 'draft')!
          .then((value) => result = value),
    );
    await tester.pumpAndSettle();

    expect(Nimvello.nav.arguments, 'draft');
    expect(Nimvello.nav.parameters, {'id': '7', 'tab': 'a'});
    expect(Nimvello.nav.to<void>('/posts/7?tab=a'), isNull);

    Nimvello.nav.back(result: 'saved');
    await tester.pumpAndSettle();
    expect(result, 'saved');
    expect(find.text('home'), findsOneWidget);

    unawaited(Nimvello.nav.off<void>('/posts/8'));
    await tester.pumpAndSettle();
    unawaited(Nimvello.nav.offAll<void>('/login'));
    await tester.pumpAndSettle();
    expect(find.text('login'), findsOneWidget);
    expect(Get.key.currentState!.canPop(), isFalse);
  });

  test('without a navigator every move fails with its route', () async {
    await Nimvello.testBoot();
    Matcher failsFor(String? route) => throwsA(
      isA<NavigationException>().having((e) => e.route, 'route', route),
    );

    expect(() => Nimvello.nav.to<void>('/a'), failsFor('/a'));
    expect(() => Nimvello.nav.off<void>('/b'), failsFor('/b'));
    expect(() => Nimvello.nav.offAll<void>('/c'), failsFor('/c'));
    expect(() => Nimvello.nav.back<void>(), failsFor(null));
  });

  test('a logout finishes without a navigator', () async {
    await Nimvello.testBoot();
    Nimvello.actingAs(const AuthUser(id: 1, name: 'Ada'));

    await Nimvello.logout();

    expect(Nimvello.auth.check, isFalse);
  });

  test('a fake records calls and answers for the pages', () async {
    final nav = FakeNav(
      arguments: 'draft',
      parameters: {'id': '7'},
      results: {'/pick': 'photos'},
    );
    await Nimvello.testBoot(nav: nav);

    expect(Nimvello.nav, same(nav));
    expect(await Nimvello.nav.to<String>('/pick'), 'photos');
    expect(await Nimvello.nav.off<String>('/other', arguments: 1), isNull);
    Nimvello.nav.back(result: true);

    expect(nav.calls, const [
      NavCall.to('/pick'),
      NavCall.off('/other', arguments: 1),
      NavCall.back(result: true),
    ]);
    expect(Nimvello.nav.arguments, 'draft');
    expect(Nimvello.nav.parameters['id'], '7');
  });

  test('logout and notification taps navigate through the fake', () async {
    final nav = FakeNav();
    await Nimvello.testBoot(
      nav: nav,
      config: const NimvelloConfig(
        appName: 'Test',
        apiBaseUrl: 'http://localhost',
      ),
    );
    Nimvello.actingAs(const AuthUser(id: 1, name: 'Ada'));

    await Nimvello.notify.handleTap(
      AppNotification(
        id: '',
        type: 'test',
        title: 'Title',
        body: 'Body',
        route: '/orders',
        createdAt: DateTime(2026),
      ),
    );
    await Nimvello.logout();

    expect(nav.calls, const [NavCall.to('/orders'), NavCall.offAll('/login')]);
  });
}
