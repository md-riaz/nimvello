import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello_desktop/src/coordinator.dart';
import 'package:nimvello_desktop/src/service.dart';
import 'package:nimvello_desktop/src/testing.dart';

void main() {
  late FakeWindowPort window;
  late FakeTrayPort tray;
  late FakeAutoStartPort autoStart;
  late FakeSingleInstancePort singleInstance;

  DesktopCoordinator coordinator({bool startHidden = false}) =>
      DesktopCoordinator(
        config: DesktopConfig(
          appId: 'com.test.app',
          appName: 'Test',
          tray: const TrayConfig(iconAsset: 'assets/icon.ico'),
          startHidden: startHidden,
        ),
        window: window,
        tray: tray,
        autoStart: autoStart,
        singleInstance: singleInstance,
      );

  setUp(() {
    window = FakeWindowPort();
    tray = FakeTrayPort();
    autoStart = FakeAutoStartPort();
    singleInstance = FakeSingleInstancePort();
  });

  test('the window phase leaves the tray and auto-start for later', () async {
    final desktop = coordinator();
    await desktop.initializeWindow();

    expect(desktop.capabilities.window, isTrue);
    expect(desktop.capabilities.singleInstance, isTrue);
    expect(desktop.capabilities.tray, isFalse);
    expect(desktop.capabilities.autoStart, isFalse);

    await desktop.initialize();

    expect(desktop.capabilities.window, isTrue);
    expect(desktop.capabilities.tray, isTrue);
    expect(desktop.capabilities.autoStart, isTrue);
    await desktop.dispose();
  });

  test('a hidden start has its tray before the window is hidden', () async {
    final desktop = coordinator(startHidden: true);
    await desktop.initializeWindow();

    expect(desktop.capabilities.tray, isTrue);
    expect(window.visible, isFalse);
    await desktop.dispose();
  });

  test('a call between the two phases waits for the rest', () async {
    final desktop = coordinator();
    await desktop.initializeWindow();

    await desktop.setTrayTooltip('Ready');

    expect(desktop.capabilities.tray, isTrue);
    await desktop.dispose();
  });
}
