import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello_desktop/nimvello_desktop.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const channel = MethodChannel(DesktopStartup.channelName);
  const events = '${DesktopStartup.channelName}/power';

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  /// Sends what the Windows plugin sends for a `WM_POWERBROADCAST`.
  Future<void> native(String method) => messenger.handlePlatformMessage(
    events,
    const StandardMethodCodec().encodeMethodCall(MethodCall(method)),
    (_) {},
  );

  void plugin() =>
      messenger.setMockMethodCallHandler(channel, (call) async => true);

  test('reports what the Windows plugin forwards', () async {
    plugin();
    final adapter = PowerStateMonitorAdapter(isWindows: () => true);
    expect(await adapter.start(), isTrue);
    final signals = <PowerSignal>[];
    adapter.signals.listen(signals.add);

    await native('suspending');
    await native('resumed');
    await native('unknown');
    await pumpEventQueue();

    expect(signals, [PowerSignal.suspending, PowerSignal.resumed]);
    await adapter.stop();
    await native('suspending');
    await pumpEventQueue();
    expect(signals, hasLength(2));
  });

  test('is unsupported on other platforms', () async {
    plugin();
    final adapter = PowerStateMonitorAdapter(isWindows: () => false);
    expect(await adapter.start(), isFalse);
  });

  test('is unsupported without the native plugin', () async {
    final adapter = PowerStateMonitorAdapter(isWindows: () => true);
    expect(await adapter.start(), isFalse);
  });
}
