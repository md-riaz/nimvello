import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello_core/nimvello_core.dart';

void main() {
  test('a hook that is still running counts as not done', () async {
    final release = Completer<void>();
    var calls = 0;
    final registry = LifecycleRegistry()
      ..hookTimeout = const Duration(milliseconds: 10)
      ..onHookError = (_, _) {}
      ..register(
        LogoutHook(
          onBeforeLogout: () async {
            if (++calls == 1) await release.future;
          },
        ),
      );

    expect(await registry.beforeLogout(), [isA<TimeoutException>()]);
    expect(await registry.beforeLogout(), [isA<TimeoutException>()]);
    expect(calls, 1, reason: 'it must not run twice at once');

    release.complete();
    expect(await registry.beforeLogout(), isEmpty);
    expect(calls, 2);
  });
}
