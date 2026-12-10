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
  error: null,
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

  test(
    'shares concurrent checks and returns a store failure distinctly',
    () async {
      final adapter = _Adapter();
      final updates = NimvelloAppUpdates(adapter: adapter);
      final first = updates.check();
      final second = updates.check();
      expect(first, same(second));
      final error = StateError('Store unavailable');
      adapter.pending.completeError(error);
      final result = await first;
      expect(result.status, UpdateStatus.failed);
      expect(result.error, same(error));
      await updates.check();
      expect(adapter.checks, 2);
    },
  );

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
    final updates = NimvelloAppUpdates.official(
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
    final updates = NimvelloAppUpdates.official();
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

    final updates = NimvelloAppUpdates.official(microsoftProductId: '9EXAMPLE');
    expect((await updates.check()).status, UpdateStatus.failed);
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
    final updates = NimvelloAppUpdates(
      adapter: adapter,
      shouldDefer: () => busy,
    );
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
