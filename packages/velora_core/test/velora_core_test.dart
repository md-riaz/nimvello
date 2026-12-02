import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:velora_core/velora_core.dart';

void main() {
  tearDown(() => Get.reset());

  test('context registers services and logout hooks', () async {
    final registry = Get.put(VeloraLifecycleRegistry());
    const context = VeloraContext(_Config());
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

class _Config implements VeloraCoreConfig {
  const _Config();

  @override
  T? extension<T extends VeloraConfigExtension>() =>
      const _Extension() is T ? const _Extension() as T : null;
}

class _Extension extends VeloraConfigExtension {
  const _Extension();
}
