import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello/nimvello.dart';
import 'package:nimvello/testing.dart';

class CustomUser implements Authenticatable {
  @override
  List<String> get roles => ['admin'];
  @override
  List<String> get permissions => ['read'];
  @override
  List<String> get features => ['feature'];
  @override
  Map<String, dynamic> toJson() => {};
}

class TestController extends NimvelloController {}

class TestPlugin extends NimvelloPlugin {
  @override
  String get name => 'test';
  @override
  Future<void> register(NimvelloContext context) async =>
      context.put<String>('plugin');
}

void main() {
  tearDown(() async => Nimvello.reset());

  test('test boot provides isolated storage and default services', () async {
    await Nimvello.testBoot(plugins: [TestPlugin()]);
    expect(Get.testMode, isTrue);
    expect(Nimvello.config.notifications.enabled, isFalse);
    expect(Nimvello.storage, isA<FakeStorage>());
    expect(Get.find<String>(), 'plugin');
    await Nimvello.storage.setToken('token');
    await Nimvello.storage.setJson('key', {'value': 1});
    expect(await Nimvello.storage.getToken(), 'token');
    expect(Nimvello.storage.getJson('key'), {'value': 1});
    await Nimvello.testBoot();
    expect(await Nimvello.storage.getToken(), isNull);
    expect(Nimvello.storage.getJson('key'), isNull);
    expect(Nimvello.plugins, isEmpty);
    await Nimvello.reset();
    expect(Get.isRegistered<AuthService>(), isFalse);
  });

  test(
    'default and custom users are available with their proper types',
    () async {
      await Nimvello.testBoot();
      Nimvello.auth.currentUser.value = const AuthUser(id: 1, name: 'Ada');
      final AuthUser? user = Nimvello.auth.user;
      expect(user?.name, 'Ada');
      expect(Nimvello.auth.userAs<AuthUser>(), same(user));
      final custom = CustomUser();
      Nimvello.auth.currentUser.value = custom;
      expect(Nimvello.auth.user, isNull);
      expect(Nimvello.auth.userAs<CustomUser>(), same(custom));
      expect(Nimvello.permission.hasRole('admin'), isTrue);
      expect(Nimvello.permission.can('read'), isTrue);
    },
  );

  test('actingAs signs a user in without a request', () async {
    await Nimvello.testBoot();
    expect(Nimvello.auth.check, isFalse);
    Nimvello.actingAs(CustomUser());
    expect(Nimvello.auth.check, isTrue);
    expect(Nimvello.auth.isAuthenticated.value, isTrue);
    expect(const NimvelloAuthGuard().redirect('/home'), isNull);
    expect(Nimvello.permission.can('read'), isTrue);
    expect(Nimvello.feature.enabled('feature'), isTrue);

    await Nimvello.logout();
    expect(Nimvello.auth.check, isFalse);
    expect(Nimvello.user, isNull);
    expect(const NimvelloAuthGuard().redirect('/home'), '/login');
  });

  test('actingAs refuses to skip the login of a real app', () async {
    expect(() => Nimvello.actingAs(CustomUser()), throwsStateError);
    await Nimvello.testBoot();
    Get.testMode = false;
    expect(() => Nimvello.actingAs(CustomUser()), throwsStateError);
    expect(Nimvello.auth.check, isFalse);
  });

  test('controller errorMessage reflects the reactive error', () {
    final controller = TestController();
    expect(controller.errorMessage, isNull);
    controller.error.value = 'Oops';
    expect(controller.errorMessage, 'Oops');
    controller.clearError();
    expect(controller.errorMessage, isNull);
  });
}
