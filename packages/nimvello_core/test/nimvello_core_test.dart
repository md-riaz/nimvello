import 'dart:async';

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
    context.onBeforeLogout('service', () async {
      called = true;
    });
    expect(context.find<String>(), 'service');
    expect(context.configExtension<_Extension>(), isA<_Extension>());
    await registry.cleanup().beforeLogout();
    expect(called, isTrue);
  });

  test('a cleanup names the hooks that did not finish', () async {
    final hanging = Completer<void>();
    final failing = Completer<void>();
    final errors = <Object>[];
    final recovered = <String>[];
    final registry = LifecycleRegistry()
      ..hookTimeout = const Duration(milliseconds: 1)
      ..onHookError = ((error, _) => errors.add(error))
      ..register(const LogoutHook(id: 'ok'))
      ..register(LogoutHook(id: 'late', onBeforeLogout: () => hanging.future))
      ..register(LogoutHook(id: 'lost', onBeforeLogout: () => failing.future));

    final cleanup = registry.cleanup(
      pending: ['ok', 'gone'],
      onRecovered: recovered.add,
    );
    await cleanup.beforeLogout();
    final result = cleanup.finish() as Pending;

    expect(result.hooks, unorderedEquals(['late', 'lost', 'gone']));
    hanging.complete();
    failing.completeError(StateError('still broken'));
    await pumpEventQueue();
    expect(recovered, ['late']);
    expect(errors, hasLength(4));
  });

  test('a hook that succeeds before the run ends is clean', () async {
    final hanging = Completer<void>();
    final recovered = <String>[];
    final registry = LifecycleRegistry()
      ..hookTimeout = const Duration(milliseconds: 1)
      ..onHookError = ((_, _) {})
      ..register(LogoutHook(id: 'late', onBeforeLogout: () => hanging.future));

    final cleanup = registry.cleanup(onRecovered: recovered.add);
    await cleanup.beforeLogout();
    hanging.complete();
    await pumpEventQueue();

    expect(cleanup.finish(), isA<Clean>());
    expect(recovered, isEmpty);
  });

  test('a second hook with the same id is refused', () {
    const hook = LogoutHook(id: 'cache');
    final registry = LifecycleRegistry()
      ..register(hook)
      ..register(hook);

    expect(
      () => registry.register(LogoutHook(id: 'cache')),
      throwsArgumentError,
    );
    registry
      ..unregister(hook)
      ..register(LogoutHook(id: 'cache'));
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
