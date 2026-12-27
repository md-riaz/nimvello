import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello/nimvello.dart';
import 'package:nimvello/testing.dart';

void main() {
  tearDown(Nimvello.reset);

  test('testBoot installs the fake, which needs no user', () async {
    final permission = FakePermissionService(
      permissions: ['users.view'],
      roles: ['editor'],
    );
    await Nimvello.testBoot(permission: permission);

    expect(Nimvello.permission, same(permission));
    expect(Nimvello.permission.can('users.view'), isTrue);
    expect(Nimvello.permission.cannot('users.delete'), isTrue);
    expect(Nimvello.permission.hasRole('editor'), isTrue);
    expect(Nimvello.permission.hasAnyRole(['admin', 'editor']), isTrue);
    expect(Nimvello.permission.hasAllPermissions(['users.view', 'x']), isFalse);
  });

  test('feature access follows the replacement', () async {
    final permission = FakePermissionService();
    await Nimvello.testBoot(permission: permission);
    Nimvello.feature
      ..register(
        const NimvelloFeature(id: 'users', name: 'Users', permission: 'view'),
      )
      ..enable('users');

    expect(Nimvello.feature.canAccess('users'), isFalse);
    permission.permissions.add('view');
    expect(Nimvello.feature.canAccess('users'), isTrue);
  });

  testWidgets('an Obx follows the fake', (tester) async {
    final permission = FakePermissionService();
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Obx(() => Text(permission.hasRole('admin') ? 'admin' : 'guest')),
      ),
    );
    expect(find.text('guest'), findsOneWidget);

    permission.roles.add('admin');
    await tester.pump();

    expect(find.text('admin'), findsOneWidget);
  });
}
