import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:nimvello_core/nimvello_core.dart';

void main() {
  tearDown(() => Get.reset());

  test('context registers services and logout hooks', () async {
    final registry = Get.put(LifecycleRegistry());
    const context = NimvelloContext(_Config());
    var called = false;
    context.put<String>('service');
    context.onBeforeLogout(() async {
      called = true;
    });
    expect(context.find<String>(), 'service');
    expect(context.configExtension<_Extension>(), isA<_Extension>());
    await registry.beforeLogout();
    expect(called, isTrue);
  });
}

class _Config implements NimvelloCoreConfig {
  const _Config();

  @override
  T? extension<T extends NimvelloConfigExtension>() =>
      const _Extension() is T ? const _Extension() as T : null;
}

class _Extension extends NimvelloConfigExtension {
  const _Extension();
}
