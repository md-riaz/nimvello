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

  test('boot replaces the service of an earlier boot', () async {
    await Nimvello.testBoot();
    Nimvello.actingAs(const AuthUser(id: 1, name: 'Ada'));
    Nimvello.feature
      ..register(
        const NimvelloFeature(id: 'users', name: 'Users', permission: 'view'),
      )
      ..enable('users');
    final permission = FakePermissionService(permissions: ['view']);

    await _bootAgain(permission);

    expect(Nimvello.permission, same(permission));
    expect(Nimvello.feature.canAccess('users'), isTrue);
    expect(
      Nimvello.notify.canHandleNotification(
        AppNotification(
          id: '1',
          type: 't',
          createdAt: DateTime(2026),
          title: 't',
          body: 'b',
          permission: 'view',
        ),
      ),
      isTrue,
    );
  });

  test('a later boot that fails keeps the earlier service', () async {
    final first = FakePermissionService();
    await Nimvello.testBoot(permission: first);

    await expectLater(
      _bootAgain(FakePermissionService(), plugins: [_FailingPlugin()]),
      throwsStateError,
    );

    expect(Nimvello.permission, same(first));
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

Future<void> _bootAgain(
  PermissionService permission, {
  List<NimvelloPlugin> plugins = const [],
}) => Nimvello.boot(
  config: const NimvelloConfig(
    appName: 'Again',
    apiBaseUrl: 'http://localhost',
    notifications: NotificationConfig(enabled: false),
  ),
  storage: FakeStorage(),
  permission: permission,
  plugins: plugins,
  deferStartup: false,
);

class _FailingPlugin extends NimvelloPlugin {
  @override
  String get name => 'failing';

  @override
  Future<void> register(NimvelloContext context) async =>
      throw StateError('no');
}
