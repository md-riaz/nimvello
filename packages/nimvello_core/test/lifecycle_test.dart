import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello_core/nimvello_core.dart';

void main() {
  late Completer<void> release;
  late int calls;
  late LifecycleRegistry registry;

  setUp(() {
    release = Completer<void>();
    calls = 0;
    registry = LifecycleRegistry()
      ..hookTimeout = const Duration(milliseconds: 10)
      ..onHookError = (_, _) {}
      ..register(
        LogoutHook(
          onBeforeLogout: () async {
            if (++calls == 1) await release.future;
          },
        ),
      );
  });

  test('a logout runs a hook again although an earlier call hangs', () async {
    expect(await registry.beforeLogout(), [isA<TimeoutException>()]);
    expect(await registry.beforeLogout(), isEmpty);
    expect(calls, 2);
  });

  test('settle reports a call that is still running', () async {
    await registry.beforeLogout();
    expect(await registry.settle(), [isA<TimeoutException>()]);

    release.complete();
    expect(await registry.settle(), isEmpty);
  });
}
