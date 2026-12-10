import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:nimvello_core/nimvello_core.dart';
import 'package:nimvello_desktop/nimvello_desktop.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeWindowsDriver implements WindowsPermissionDriver {
  final Map<String, String?> registryValues = {};
  final List<String> openedUris = [];
  bool openResult = true;
  bool throwOnRead = false;
  bool throwOnOpen = false;

  static String _key(
    WindowsRegistryHive hive,
    String subKey,
    String valueName,
  ) => '${hive.name}:$subKey:$valueName';

  void setValue(
    WindowsRegistryHive hive,
    String subKey,
    String valueName,
    String? value,
  ) {
    registryValues[_key(hive, subKey, valueName)] = value;
  }

  @override
  String? readRegistryString(
    WindowsRegistryHive hive,
    String subKey,
    String valueName,
  ) {
    if (throwOnRead) throw StateError('Registry read failure');
    return registryValues[_key(hive, subKey, valueName)];
  }

  @override
  bool openSettingsUri(String uri) {
    openedUris.add(uri);
    if (throwOnOpen) throw StateError('ShellExecute failure');
    return openResult;
  }
}

class _FakeMacOsDriver implements MacOsPermissionDriver {
  MacOsAvAuthorizationStatus? micStatus =
      MacOsAvAuthorizationStatus.notDetermined;
  bool? micRequestResult = true;
  bool? accessibilityStatus = false;
  bool? accessibilityRequestResult = true;
  bool? inputMonitoringStatus = false;
  bool? inputMonitoringRequestResult = true;
  bool openResult = true;
  bool throwOnCall = false;

  int micChecks = 0;
  int micRequests = 0;
  int accessibilityChecks = 0;
  int accessibilityRequests = 0;
  int inputChecks = 0;
  int inputRequests = 0;
  final List<String> openedUrls = [];

  @override
  MacOsAvAuthorizationStatus? checkMicrophoneStatus() {
    if (throwOnCall) throw StateError('AVFoundation unavailable');
    micChecks++;
    return micStatus;
  }

  @override
  Future<bool?> requestMicrophoneAccess() async {
    if (throwOnCall) throw StateError('AVFoundation unavailable');
    micRequests++;
    return micRequestResult;
  }

  @override
  bool? checkAccessibilityTrusted() {
    if (throwOnCall) throw StateError('ApplicationServices unavailable');
    accessibilityChecks++;
    return accessibilityStatus;
  }

  @override
  bool? requestAccessibilityTrustedWithPrompt() {
    if (throwOnCall) throw StateError('ApplicationServices unavailable');
    accessibilityRequests++;
    return accessibilityRequestResult;
  }

  @override
  bool? checkInputMonitoringPreflight() {
    if (throwOnCall) throw StateError('CoreGraphics unavailable');
    inputChecks++;
    return inputMonitoringStatus;
  }

  @override
  bool? requestInputMonitoringAccess() {
    if (throwOnCall) throw StateError('CoreGraphics unavailable');
    inputRequests++;
    return inputMonitoringRequestResult;
  }

  @override
  Future<bool> openSystemSettingsUrl(String url) async {
    openedUrls.add(url);
    if (throwOnCall) throw StateError('open failed');
    return openResult;
  }
}

class _TestConfig implements NimvelloCoreConfig {
  const _TestConfig();

  @override
  T? extension<T extends NimvelloConfigExtension>() => null;
}

void main() {
  group('DesktopPermissions & FakePermissionPort', () {
    test('check and isGranted reflect current port statuses', () async {
      final port = FakePermissionPort(
        statuses: {
          DesktopPermission.microphone: PermissionStatus.granted,
          DesktopPermission.accessibility: PermissionStatus.denied,
        },
      );
      final permissions = DesktopPermissions(port: port);

      final mic = await permissions.check(DesktopPermission.microphone);
      final ax = await permissions.check(DesktopPermission.accessibility);
      final input = await permissions.check(DesktopPermission.inputMonitoring);

      expect(mic, PermissionStatus.granted);
      expect(mic.isGranted, isTrue);
      expect(ax, PermissionStatus.denied);
      expect(ax.isGranted, isFalse);
      expect(input, PermissionStatus.notDetermined);
      expect(port.checkedPermissions, [
        DesktopPermission.microphone,
        DesktopPermission.accessibility,
        DesktopPermission.inputMonitoring,
      ]);
    });

    test('checkAll returns unmodifiable map for all or subset', () async {
      final port = FakePermissionPort(
        statuses: {
          DesktopPermission.microphone: PermissionStatus.granted,
          DesktopPermission.accessibility: PermissionStatus.restricted,
          DesktopPermission.inputMonitoring: PermissionStatus.denied,
        },
      );
      final permissions = DesktopPermissions(port: port);

      final all = await permissions.checkAll();
      expect(all, {
        DesktopPermission.microphone: PermissionStatus.granted,
        DesktopPermission.accessibility: PermissionStatus.restricted,
        DesktopPermission.inputMonitoring: PermissionStatus.denied,
      });
      expect(
        () => all[DesktopPermission.microphone] = PermissionStatus.denied,
        throwsUnsupportedError,
      );

      final subset = await permissions.checkAll([DesktopPermission.microphone]);
      expect(subset.keys, [DesktopPermission.microphone]);
    });

    test(
      'request updates notDetermined and optionally opens settings on denial',
      () async {
        final port = FakePermissionPort(
          requestOutcomes: {
            DesktopPermission.accessibility: PermissionStatus.denied,
          },
        );
        final permissions = DesktopPermissions(port: port);

        // notDetermined defaults to granted on request.
        final mic = await permissions.request(
          DesktopPermission.microphone,
          openSettingsIfDenied: true,
        );
        expect(mic, PermissionStatus.granted);
        expect(port.openedSettingsFor, isEmpty);

        // Explicit denial triggers settings deep-link when opted in.
        final ax = await permissions.request(
          DesktopPermission.accessibility,
          openSettingsIfDenied: true,
        );
        expect(ax, PermissionStatus.denied);
        expect(port.openedSettingsFor, [DesktopPermission.accessibility]);

        // Without openSettingsIfDenied, settings are not opened.
        await permissions.request(DesktopPermission.accessibility);
        expect(port.openedSettingsFor, [DesktopPermission.accessibility]);
      },
    );

    test('openSettings delegates to port', () async {
      final port = FakePermissionPort(openSettingsResult: true);
      final permissions = DesktopPermissions(port: port);

      expect(
        await permissions.openSettings(DesktopPermission.inputMonitoring),
        isTrue,
      );
      expect(port.openedSettingsFor, [DesktopPermission.inputMonitoring]);

      port.openSettingsResult = false;
      expect(
        await permissions.openSettings(DesktopPermission.microphone),
        isFalse,
      );
    });

    test('FakePermissionPort supports unsupported simulation', () async {
      final port = FakePermissionPort(supported: false);
      final permissions = DesktopPermissions(port: port);

      expect(
        await permissions.check(DesktopPermission.microphone),
        PermissionStatus.unsupported,
      );
      expect(
        await permissions.request(
          DesktopPermission.microphone,
          openSettingsIfDenied: true,
        ),
        PermissionStatus.unsupported,
      );
      expect(
        await permissions.openSettings(DesktopPermission.microphone),
        isFalse,
      );
    });
  });

  group('UnsupportedPermissionPort', () {
    test('returns unsupported and false for all operations', () async {
      const port = UnsupportedPermissionPort();
      for (final permission in DesktopPermission.values) {
        expect(await port.check(permission), PermissionStatus.unsupported);
        expect(await port.request(permission), PermissionStatus.unsupported);
        expect(await port.openSettings(permission), isFalse);
      }
    });
  });

  group('PermissionsAdapter', () {
    test('routes to macOS, Windows, or unsupported fallback', () async {
      final macos = FakePermissionPort(
        statuses: {DesktopPermission.microphone: PermissionStatus.restricted},
      );
      final windows = FakePermissionPort(
        statuses: {DesktopPermission.microphone: PermissionStatus.granted},
      );

      final macAdapter = PermissionsAdapter(
        macos: macos,
        windows: windows,
        isMacOs: true,
        isWindows: false,
      );
      expect(
        await macAdapter.check(DesktopPermission.microphone),
        PermissionStatus.restricted,
      );
      expect(macos.checkedPermissions, [DesktopPermission.microphone]);
      expect(windows.checkedPermissions, isEmpty);

      final winAdapter = PermissionsAdapter(
        macos: macos,
        windows: windows,
        isMacOs: false,
        isWindows: true,
      );
      expect(
        await winAdapter.check(DesktopPermission.microphone),
        PermissionStatus.granted,
      );
      expect(windows.checkedPermissions, [DesktopPermission.microphone]);

      final linuxAdapter = PermissionsAdapter(
        macos: macos,
        windows: windows,
        isMacOs: false,
        isWindows: false,
      );
      expect(
        await linuxAdapter.check(DesktopPermission.microphone),
        PermissionStatus.unsupported,
      );
      expect(
        await linuxAdapter.request(DesktopPermission.accessibility),
        PermissionStatus.unsupported,
      );
      expect(
        await linuxAdapter.openSettings(DesktopPermission.inputMonitoring),
        isFalse,
      );
    });
  });

  group('WindowsPermissionAdapter', () {
    const micKey =
        r'SOFTWARE\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\microphone';
    const nonPackagedMicKey =
        r'SOFTWARE\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\microphone\NonPackaged';

    test('returns unsupported when not running on Windows', () async {
      final driver = _FakeWindowsDriver();
      final adapter = WindowsPermissionAdapter(
        driver: driver,
        isWindowsOverride: false,
      );
      expect(
        await adapter.check(DesktopPermission.microphone),
        PermissionStatus.unsupported,
      );
      expect(
        await adapter.request(DesktopPermission.microphone),
        PermissionStatus.unsupported,
      );
      expect(await adapter.openSettings(DesktopPermission.microphone), isFalse);
    });

    test('checks microphone privacy ConsentStore across hives', () async {
      final driver = _FakeWindowsDriver();
      final adapter = WindowsPermissionAdapter(
        driver: driver,
        isWindowsOverride: true,
      );

      // Default / Allow -> granted
      expect(
        await adapter.check(DesktopPermission.microphone),
        PermissionStatus.granted,
      );

      driver.setValue(
        WindowsRegistryHive.localMachine,
        micKey,
        'Value',
        'Allow',
      );
      driver.setValue(
        WindowsRegistryHive.currentUser,
        micKey,
        'Value',
        'Allow',
      );
      driver.setValue(
        WindowsRegistryHive.currentUser,
        nonPackagedMicKey,
        'Value',
        'Allow',
      );
      expect(
        await adapter.check(DesktopPermission.microphone),
        PermissionStatus.granted,
      );

      // NonPackaged Deny -> denied
      driver.setValue(
        WindowsRegistryHive.currentUser,
        nonPackagedMicKey,
        'Value',
        ' Deny ',
      );
      expect(
        await adapter.check(DesktopPermission.microphone),
        PermissionStatus.denied,
      );

      // HKCU Deny -> denied
      driver.setValue(
        WindowsRegistryHive.currentUser,
        nonPackagedMicKey,
        'Value',
        'Allow',
      );
      driver.setValue(WindowsRegistryHive.currentUser, micKey, 'Value', 'Deny');
      expect(
        await adapter.check(DesktopPermission.microphone),
        PermissionStatus.denied,
      );

      // HKLM Deny -> denied
      driver.setValue(
        WindowsRegistryHive.currentUser,
        micKey,
        'Value',
        'Allow',
      );
      driver.setValue(
        WindowsRegistryHive.localMachine,
        micKey,
        'Value',
        'deny',
      );
      expect(
        await adapter.check(DesktopPermission.microphone),
        PermissionStatus.denied,
      );
    });

    test(
      'checks accessibility and inputMonitoring as granted on Windows',
      () async {
        final driver = _FakeWindowsDriver();
        final adapter = WindowsPermissionAdapter(
          driver: driver,
          isWindowsOverride: true,
        );

        expect(
          await adapter.check(DesktopPermission.accessibility),
          PermissionStatus.granted,
        );
        expect(
          await adapter.check(DesktopPermission.inputMonitoring),
          PermissionStatus.granted,
        );
        expect(
          await adapter.request(DesktopPermission.accessibility),
          PermissionStatus.granted,
        );
        expect(
          await adapter.request(DesktopPermission.inputMonitoring),
          PermissionStatus.granted,
        );
      },
    );

    test('opens expected ms-settings URIs and handles errors', () async {
      final driver = _FakeWindowsDriver();
      final adapter = WindowsPermissionAdapter(
        driver: driver,
        isWindowsOverride: true,
      );

      expect(await adapter.openSettings(DesktopPermission.microphone), isTrue);
      expect(
        await adapter.openSettings(DesktopPermission.accessibility),
        isTrue,
      );
      expect(
        await adapter.openSettings(DesktopPermission.inputMonitoring),
        isTrue,
      );
      expect(driver.openedUris, [
        WindowsPermissionAdapter.microphoneSettingsUri,
        WindowsPermissionAdapter.accessibilitySettingsUri,
        WindowsPermissionAdapter.inputMonitoringSettingsUri,
      ]);

      driver.throwOnRead = true;
      expect(
        await adapter.check(DesktopPermission.microphone),
        PermissionStatus.unsupported,
      );

      driver.throwOnOpen = true;
      expect(await adapter.openSettings(DesktopPermission.microphone), isFalse);
    });

    test(
      'live Win32 registry check runs without throwing on Windows host',
      () async {
        final adapter = WindowsPermissionAdapter();
        final mic = await adapter.check(DesktopPermission.microphone);
        final ax = await adapter.check(DesktopPermission.accessibility);
        final input = await adapter.check(DesktopPermission.inputMonitoring);

        expect(mic, anyOf(PermissionStatus.granted, PermissionStatus.denied));
        expect(ax, PermissionStatus.granted);
        expect(input, PermissionStatus.granted);
      },
      skip: !Platform.isWindows,
    );
  });

  group('MacOsPermissionAdapter', () {
    test('returns unsupported when not running on macOS', () async {
      final driver = _FakeMacOsDriver();
      final adapter = MacOsPermissionAdapter(
        driver: driver,
        isMacOsOverride: false,
      );
      expect(
        await adapter.check(DesktopPermission.microphone),
        PermissionStatus.unsupported,
      );
      expect(
        await adapter.request(DesktopPermission.accessibility),
        PermissionStatus.unsupported,
      );
      expect(
        await adapter.openSettings(DesktopPermission.inputMonitoring),
        isFalse,
      );
    });

    test(
      'maps AVAuthorizationStatus for microphone check and request',
      () async {
        final driver = _FakeMacOsDriver();
        final adapter = MacOsPermissionAdapter(
          driver: driver,
          isMacOsOverride: true,
        );

        driver.micStatus = MacOsAvAuthorizationStatus.notDetermined;
        expect(
          await adapter.check(DesktopPermission.microphone),
          PermissionStatus.notDetermined,
        );

        driver.micStatus = MacOsAvAuthorizationStatus.restricted;
        expect(
          await adapter.check(DesktopPermission.microphone),
          PermissionStatus.restricted,
        );

        driver.micStatus = MacOsAvAuthorizationStatus.denied;
        expect(
          await adapter.check(DesktopPermission.microphone),
          PermissionStatus.denied,
        );

        driver.micStatus = MacOsAvAuthorizationStatus.authorized;
        expect(
          await adapter.check(DesktopPermission.microphone),
          PermissionStatus.granted,
        );

        driver.micStatus = MacOsAvAuthorizationStatus.unknown;
        expect(
          await adapter.check(DesktopPermission.microphone),
          PermissionStatus.unsupported,
        );

        driver.micRequestResult = true;
        expect(
          await adapter.request(DesktopPermission.microphone),
          PermissionStatus.granted,
        );

        driver.micRequestResult = false;
        driver.micStatus = MacOsAvAuthorizationStatus.restricted;
        expect(
          await adapter.request(DesktopPermission.microphone),
          PermissionStatus.restricted,
        );

        driver.micRequestResult = null;
        expect(
          await adapter.request(DesktopPermission.microphone),
          PermissionStatus.unsupported,
        );
        expect(driver.micRequests, 3);
      },
    );

    test('checks and requests Accessibility and Input Monitoring', () async {
      final driver = _FakeMacOsDriver();
      final adapter = MacOsPermissionAdapter(
        driver: driver,
        isMacOsOverride: true,
      );

      driver.accessibilityStatus = false;
      expect(
        await adapter.check(DesktopPermission.accessibility),
        PermissionStatus.denied,
      );
      driver.accessibilityRequestResult = true;
      expect(
        await adapter.request(DesktopPermission.accessibility),
        PermissionStatus.granted,
      );

      driver.inputMonitoringStatus = false;
      expect(
        await adapter.check(DesktopPermission.inputMonitoring),
        PermissionStatus.denied,
      );
      driver.inputMonitoringRequestResult = false;
      expect(
        await adapter.request(DesktopPermission.inputMonitoring),
        PermissionStatus.denied,
      );

      driver.inputMonitoringStatus = null;
      expect(
        await adapter.check(DesktopPermission.inputMonitoring),
        PermissionStatus.unsupported,
      );
      expect(driver.accessibilityChecks, 1);
      expect(driver.accessibilityRequests, 1);
      expect(driver.inputChecks, 2);
      expect(driver.inputRequests, 1);
    });

    test(
      'opens Privacy & Security panes and handles driver failures',
      () async {
        final driver = _FakeMacOsDriver();
        final adapter = MacOsPermissionAdapter(
          driver: driver,
          isMacOsOverride: true,
        );

        expect(
          await adapter.openSettings(DesktopPermission.microphone),
          isTrue,
        );
        expect(
          await adapter.openSettings(DesktopPermission.accessibility),
          isTrue,
        );
        expect(
          await adapter.openSettings(DesktopPermission.inputMonitoring),
          isTrue,
        );
        expect(driver.openedUrls, [
          MacOsPermissionAdapter.microphoneSettingsUrl,
          MacOsPermissionAdapter.accessibilitySettingsUrl,
          MacOsPermissionAdapter.inputMonitoringSettingsUrl,
        ]);

        driver.throwOnCall = true;
        expect(
          await adapter.check(DesktopPermission.microphone),
          PermissionStatus.unsupported,
        );
        expect(
          await adapter.request(DesktopPermission.accessibility),
          PermissionStatus.unsupported,
        );
        expect(
          await adapter.openSettings(DesktopPermission.microphone),
          isFalse,
        );
      },
    );
  });

  group('NimvelloDesktopPlugin & NimvelloDesktop.permissions', () {
    tearDown(() => Get.reset());

    test('registers DesktopPermissions on NimvelloDesktop facade', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      SharedPreferences.setMockInitialValues({});
      Get.testMode = true;
      final fakePermissions = FakePermissionPort(
        statuses: {
          DesktopPermission.microphone: PermissionStatus.granted,
          DesktopPermission.accessibility: PermissionStatus.denied,
        },
      );
      final plugin = NimvelloDesktopPlugin(
        config: const DesktopConfig(
          appId: 'com.test.permissions',
          appName: 'Permissions Test',
          singleInstance: false,
          persistWindowBounds: false,
        ),
        permissionPort: fakePermissions,
      );

      await plugin.register(const NimvelloContext(_TestConfig()));

      expect(
        await NimvelloDesktop.permissions.check(DesktopPermission.microphone),
        PermissionStatus.granted,
      );
      expect(
        await NimvelloDesktop.permissions.check(
          DesktopPermission.accessibility,
        ),
        PermissionStatus.denied,
      );
      await NimvelloDesktop.service.dispose();
    });
  });
}
