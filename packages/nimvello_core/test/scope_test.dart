import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:nimvello_core/nimvello_core.dart';

void main() {
  tearDown(Get.reset);

  test('registrations reach GetX with publish, replacing what is there', () {
    Get.put<_Thing>(_Thing('app'));
    final scope = NimvelloScope()..put<_Thing>(_Thing('boot'));

    expect(scope.find<_Thing>().name, 'boot');
    expect(Get.find<_Thing>().name, 'app');

    scope.publish();

    expect(Get.find<_Thing>().name, 'boot');
  });

  test('a service gets onInit when staged and onClose on dispose', () async {
    final service = _Service();
    final scope = NimvelloScope()..put<_Service>(service);
    expect(service.log, ['init']);

    await scope.dispose();

    expect(service.log, ['init', 'close']);
    expect(Get.isRegistered<_Service>(), isFalse);
  });

  test('a lazy registration is built on first use and removed', () async {
    var built = 0;
    final scope = NimvelloScope()
      ..lazyPut<_Thing>(() => _Thing('${++built}'))
      ..publish();
    expect(built, 0);
    expect(Get.find<_Thing>().name, '1');

    await scope.dispose();

    expect(Get.isRegistered<_Thing>(), isFalse);
  });

  test('dispose reverses creation and survives a failing disposer', () async {
    final errors = <Object>[];
    final onError = FlutterError.onError;
    FlutterError.onError = (details) => errors.add(details.exception);
    addTearDown(() => FlutterError.onError = onError);
    final log = <int>[];
    final scope = NimvelloScope()
      ..onDispose(() => log.add(1))
      ..onDispose(() async => throw StateError('no'))
      ..onDispose(() => log.add(3));

    await scope.dispose();

    expect(log, [3, 1]);
    expect(errors, [isA<StateError>()]);
    expect(() => scope.put<_Thing>(_Thing('late')), throwsStateError);
    expect(scope.publish, throwsStateError);
  });

  test('stops run at once, and disposers wait for them', () async {
    final gate = Completer<void>();
    final log = <String>[];
    final scope = NimvelloScope()
      ..onDispose(() => log.add('close'))
      ..onStop(() async {
        log.add('stopping');
        await gate.future;
        log.add('stopped');
      });

    final disposed = scope.dispose();
    expect(log, ['stopping']);

    await pumpEventQueue();
    expect(log, ['stopping']);
    gate.complete();
    await disposed;

    expect(log, ['stopping', 'stopped', 'close']);
    expect(() => scope.onStop(() => log.add('late')), throwsStateError);
    expect(log.last, 'late');
  });
}

class _Thing {
  _Thing(this.name);

  final String name;
}

class _Service extends GetxService {
  final log = <String>[];

  @override
  void onInit() {
    super.onInit();
    log.add('init');
  }

  @override
  void onClose() {
    log.add('close');
    super.onClose();
  }
}
