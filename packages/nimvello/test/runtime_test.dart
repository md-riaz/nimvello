import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello/nimvello.dart';
import 'package:nimvello/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _config = NimvelloConfig(appName: 'Test', apiBaseUrl: 'http://localhost');

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(Nimvello.reset);

  /// What a boot puts in GetX.
  void expectNothingInGetX() {
    expect(Get.isRegistered<NimvelloConfig>(), isFalse);
    expect(Get.isRegistered<NimvelloStorage>(), isFalse);
    expect(Get.isRegistered<ApiClient>(), isFalse);
    expect(Get.isRegistered<ApiHttpClient>(), isFalse);
    expect(Get.isRegistered<NimvelloApiService>(), isFalse);
    expect(Get.isRegistered<LifecycleRegistry>(), isFalse);
    expect(Get.isRegistered<AuthService>(), isFalse);
    expect(Get.isRegistered<NimvelloNav>(), isFalse);
    expect(Get.isRegistered<LogoutCoordinator>(), isFalse);
    expect(Get.isRegistered<PermissionService>(), isFalse);
    expect(Get.isRegistered<FeatureService>(), isFalse);
    expect(Get.isRegistered<FeatureCheck>(), isFalse);
    expect(Get.isRegistered<_Service>(), isFalse);
    expect(Get.isRegistered<_Lazy>(), isFalse);
    expect(Nimvello.isBooted, isFalse);
    expect(() => Nimvello.auth, throwsStateError);
  }

  Future<void> expectBootSucceeds() async {
    await Nimvello.boot(
      config: _config,
      storage: FakeStorage(),
      plugins: [_Plugin('one')],
      deferStartup: false,
    );
    expect(Nimvello.isBooted, isTrue);
    expect(Get.find<AuthService>(), same(Nimvello.auth));
    expect(Get.isRegistered<_Service>(), isTrue);
  }

  test('a boot that fails in storage can be retried', () async {
    const channel = MethodChannel('plugins.flutter.io/shared_preferences');
    SharedPreferences.resetStatic();
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      channel,
      (_) => throw PlatformException(code: 'broken'),
    );
    addTearDown(
      () => binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        null,
      ),
    );

    await expectLater(
      Nimvello.boot(config: _config),
      throwsA(isA<StorageException>()),
    );

    expectNothingInGetX();
    await expectBootSucceeds();
  });

  test('a boot that fails in auth can be retried', () async {
    await expectLater(
      Nimvello.boot(config: _config, storage: _BrokenStorage()),
      throwsA(anything),
    );

    expectNothingInGetX();
    await expectBootSucceeds();
  });

  for (var failing = 0; failing < 3; failing++) {
    test('a boot that fails in plugin $failing can be retried', () async {
      final log = <String>[];
      await expectLater(
        Nimvello.boot(
          config: _config,
          storage: FakeStorage(),
          plugins: [
            for (var i = 0; i < 3; i++)
              _Plugin('$i', log: log, fails: i == failing),
          ],
        ),
        throwsStateError,
      );

      expectNothingInGetX();
      // The failing one disposes what it opened, too.
      expect(log, [for (var i = failing; i >= 0; i--) 'dispose $i']);
      await expectBootSucceeds();
    });
  }

  test('a plugin sees the services before GetX does', () async {
    final plugin = _Probe();

    await Nimvello.testBoot(plugins: [_Plugin('one'), plugin]);

    expect(plugin.found, same(Nimvello.api));
    expect(plugin.sawInGetX, isFalse);
    expect(plugin.sawBooted, isFalse);
    expect(Get.find<_Service>(), same(plugin.earlier));
  });

  test('a second boot throws, also while the first one runs', () async {
    final slow = _Slow();
    final first = Nimvello.boot(
      config: _config,
      storage: FakeStorage(),
      plugins: [slow],
    );
    await expectLater(
      Nimvello.boot(config: _config, storage: FakeStorage()),
      throwsStateError,
    );
    slow.gate.complete();
    await first;

    await expectLater(
      Nimvello.boot(config: _config, storage: FakeStorage()),
      throwsStateError,
    );
    expect(Nimvello.isBooted, isTrue);
  });

  test('reset during a boot fails it', () async {
    final slow = _Slow();
    final boot = Nimvello.boot(
      config: _config,
      storage: FakeStorage(),
      plugins: [slow],
    );
    final failed = expectLater(boot, throwsStateError);
    await slow.started.future;

    await Nimvello.reset();
    slow.gate.complete();
    await failed;

    expectNothingInGetX();
    await expectBootSucceeds();
  });

  test('reset ends sign-ins at once, before a slow disposer ends', () async {
    final storage = FakeStorage();
    final driver = FakeAuthDriver();
    final slow = _SlowDisposal();
    // Also when an expectation fails, or the tearDown's reset never ends.
    addTearDown(() {
      if (!slow.gate.isCompleted) slow.gate.complete();
    });
    await Nimvello.testBoot(
      storage: storage,
      authDriver: driver,
      plugins: [slow],
    );
    final auth = Nimvello.auth;

    final reset = Nimvello.reset();
    await expectLater(auth.login('me'), throwsA(isA<AuthCancelledException>()));
    expect(auth.check, isFalse);
    expect(await AuthService.storedSecret(storage), isNull);

    slow.gate.complete();
    await reset;
  });

  test('a boot that reset ended does not replace the later report', () async {
    final slow = _Slow();
    final first = expectLater(
      Nimvello.boot(
        config: _config,
        storage: FakeStorage(),
        plugins: [slow],
        timer: BootTimer(),
      ),
      throwsStateError,
    );
    await slow.started.future;
    await Nimvello.reset();

    await Nimvello.boot(
      config: _config,
      storage: FakeStorage(),
      timer: BootTimer(),
      deferStartup: false,
    );
    final report = Nimvello.bootReport;
    slow.gate.complete();
    await first;

    expect(report, isNotNull);
    expect(Nimvello.bootReport, same(report));
  });

  test('dispose runs in the reverse order of creation', () async {
    final log = <String>[];
    await Nimvello.testBoot(
      plugins: [
        _Plugin('first', log: log),
        _Plugin('second', log: log),
      ],
    );
    final runtime = Nimvello.runtime;

    await runtime.dispose();

    expect(log, ['dispose second', 'dispose first']);
    expect(runtime.isDisposed, isTrue);
    expectNothingInGetX();
    await runtime.dispose();
    expect(log, hasLength(2));
  });

  test('a failing disposer does not skip the rest', () async {
    final errors = <Object>[];
    final onError = FlutterError.onError;
    FlutterError.onError = (details) => errors.add(details.exception);
    addTearDown(() => FlutterError.onError = onError);
    final log = <String>[];
    await Nimvello.testBoot(
      plugins: [
        _Plugin('first', log: log),
        _Plugin('second', log: log, disposeFails: true),
        _Plugin('third', log: log),
      ],
    );

    await Nimvello.reset();

    expect(log, ['dispose third', 'dispose second', 'dispose first']);
    expect(errors, [isA<StateError>()]);
    expectNothingInGetX();
  });
}

class _Service {}

class _Lazy {}

class _Plugin extends NimvelloPlugin {
  _Plugin(this.name, {this.log, this.fails = false, this.disposeFails = false});

  @override
  final String name;
  final List<String>? log;
  final bool fails;
  final bool disposeFails;

  @override
  Future<void> register(NimvelloContext context) async {
    context.onDispose(() {
      log?.add('dispose $name');
      if (disposeFails) throw StateError('cannot close');
    });
    context
      ..put<_Service>(_Service())
      ..lazyPut<_Lazy>(_Lazy.new);
    if (fails) throw StateError('broken plugin');
  }
}

class _Probe extends NimvelloPlugin {
  ApiClient? found;
  _Service? earlier;
  bool? sawInGetX;
  bool? sawBooted;

  @override
  String get name => 'probe';

  @override
  Future<void> register(NimvelloContext context) async {
    found = context.find<ApiClient>();
    earlier = context.find<_Service>();
    sawInGetX = Get.isRegistered<ApiClient>() || Get.isRegistered<_Service>();
    sawBooted = Nimvello.isBooted;
  }
}

class _Slow extends NimvelloPlugin {
  final started = Completer<void>();
  final gate = Completer<void>();

  @override
  String get name => 'slow';

  @override
  Future<void> register(NimvelloContext context) async {
    started.complete();
    await gate.future;
  }
}

class _SlowDisposal extends NimvelloPlugin {
  final gate = Completer<void>();

  @override
  String get name => 'slow_disposal';

  @override
  Future<void> register(NimvelloContext context) async =>
      context.onDispose(() => gate.future);
}

class _BrokenStorage extends FakeStorage {
  @override
  Future<String?> getToken() async => throw StateError('broken storage');

  @override
  T? get<T>(String key) => throw StateError('broken storage');

  @override
  Map<String, dynamic>? getJson(String key) =>
      throw StateError('broken storage');
}
