import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:velora_app_updates/velora_app_updates.dart';

const _offer = (
  status: VeloraUpdateStatus.available,
  version: '132',
  canUpdateInApp: true,
  error: null,
);

class _Adapter implements VeloraStoreUpdateAdapter {
  int checks = 0;
  int installs = 0;
  final pending = Completer<VeloraUpdateCheck>();

  @override
  Future<VeloraUpdateCheck> check() {
    checks++;
    return pending.future;
  }

  @override
  Future<VeloraUpdateAction> update(VeloraUpdateCheck offer) async {
    installs++;
    return VeloraUpdateAction.cancelled;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'shares concurrent checks and returns a store failure distinctly',
    () async {
      final adapter = _Adapter();
      final updates = VeloraAppUpdates(adapter: adapter);
      final first = updates.check();
      final second = updates.check();
      expect(first, same(second));
      final error = StateError('Store unavailable');
      adapter.pending.completeError(error);
      final result = await first;
      expect(result.status, VeloraUpdateStatus.failed);
      expect(result.error, same(error));
      await updates.check();
      expect(adapter.checks, 2);
    },
  );

  test('maps the Android headless channel result and listing links', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    const channel = MethodChannel('dev.velora/app_updates');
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
    final updates = VeloraAppUpdates.official(
      androidPackageName: 'com.example.app',
    );
    final result = await updates.check();
    expect(result.status, VeloraUpdateStatus.readyToInstall);
    expect(result.version, '132');
    expect(result.canUpdateInApp, isTrue);
    expect(updates.storeLinks.map((uri) => uri.scheme), ['market', 'https']);
  });

  test('reports unsupported independently of an up-to-date check', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final updates = VeloraAppUpdates.official();
    expect((await updates.check()).status, VeloraUpdateStatus.unsupported);
  });

  test('keeps the web listing available after a Windows store error', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    const store = MethodChannel('dev.velora/app_updates');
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

    final updates = VeloraAppUpdates.official(microsoftProductId: '9EXAMPLE');
    expect((await updates.check()).status, VeloraUpdateStatus.failed);
    expect(await updates.openStore(), VeloraUpdateAction.storeOpened);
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
    final updates = VeloraAppUpdates(adapter: adapter, shouldDefer: () => busy);
    Future<VeloraUpdateAction?>? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () {
              result = showVeloraUpdateDialog(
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
    expect(await result, VeloraUpdateAction.deferred);
    expect(adapter.installs, 0);
    busy = false;
    expect(await updates.update(_offer), VeloraUpdateAction.cancelled);
  });
}
