import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nimvello_app_updates/nimvello_app_updates.dart';

const _offer = (
  status: UpdateStatus.available,
  version: '132',
  canUpdateInApp: true,
);

class _Adapter implements StoreUpdateAdapter {
  int checks = 0;
  int installs = 0;
  final pending = Completer<UpdateCheck>();

  @override
  Future<UpdateCheck> check() {
    checks++;
    return pending.future;
  }

  @override
  Future<UpdateAction> update(UpdateCheck offer) async {
    installs++;
    return UpdateAction.cancelled;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('shares concurrent checks and throws a store failure to each', () async {
    final adapter = _Adapter();
    final updates = StoreAppUpdates(adapter: adapter);
    final first = updates.check();
    final second = updates.check();
    expect(first, same(second));
    final error = StateError('Store unavailable');
    final failed = expectLater(
      first,
      throwsA(
        isA<AppUpdateException>()
            .having((e) => e.operation, 'operation', UpdateOperation.check)
            .having((e) => e.cause, 'cause', same(error)),
      ),
    );
    adapter.pending.completeError(error);
    await failed;
    await expectLater(updates.check(), throwsA(isA<AppUpdateException>()));
    expect(adapter.checks, 2);
  });

  test('maps the Android headless channel result and listing links', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    const channel = MethodChannel('dev.nimvello/app_updates');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'check');
      return {
        'status': 'readyToInstall',
        'version': '132',
        'canUpdateInApp': true,
      };
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final updates = StoreAppUpdates.official(
      androidPackageName: 'com.example.app',
    );
    final result = await updates.check();
    expect(result.status, UpdateStatus.readyToInstall);
    expect(result.version, '132');
    expect(result.canUpdateInApp, isTrue);
    expect(updates.storeLinks.map((uri) => uri.scheme), ['market', 'https']);
  });

  test('reports unsupported independently of an up-to-date check', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final updates = StoreAppUpdates.official();
    expect((await updates.check()).status, UpdateStatus.unsupported);
  });

  test('keeps the web listing available after a Windows store error', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    const store = MethodChannel('dev.nimvello/app_updates');
    const launcher = MethodChannel('plugins.flutter.io/url_launcher');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(store, (call) async {
      throw PlatformException(code: 'store_operation_failed');
    });
    final launched = <Uri>[];
    messenger.setMockMethodCallHandler(launcher, (call) async {
      final uri = Uri.parse(call.arguments['url'] as String);
      launched.add(uri);
      return uri.scheme == 'https';
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(store, null);
      messenger.setMockMethodCallHandler(launcher, null);
    });

    final updates = StoreAppUpdates.official(microsoftProductId: '9EXAMPLE');
    await expectLater(updates.check(), throwsA(isA<AppUpdateException>()));
    expect(await updates.openStore(), UpdateAction.storeOpened);
    expect(launched, [
      Uri.parse('ms-windows-store://pdp/?productid=9EXAMPLE'),
      Uri.parse('https://apps.microsoft.com/detail/9EXAMPLE'),
    ]);
  });

  testWidgets('rechecks deferral when the user chooses to install', (
    tester,
  ) async {
    final adapter = _Adapter();
    var busy = false;
    final updates = StoreAppUpdates(adapter: adapter, shouldDefer: () => busy);
    Future<UpdateAction?>? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () {
              result = showNimvelloUpdateDialog(
                context,
                updates: updates,
                offer: _offer,
                title: 'Update available',
                updateLabel: 'Install',
                laterLabel: 'Later',
                storeLabel: 'Open store',
              );
            },
            child: const Text('Check'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Check'));
    await tester.pumpAndSettle();
    busy = true;
    await tester.tap(find.text('Install'));
    await tester.pumpAndSettle();
    expect(await result, UpdateAction.deferred);
    expect(adapter.installs, 0);
    busy = false;
    expect(await updates.update(_offer), UpdateAction.cancelled);
  });
}
