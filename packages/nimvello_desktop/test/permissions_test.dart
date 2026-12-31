import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:nimvello_core/nimvello_core.dart';
import 'package:nimvello_desktop/nimvello_desktop.dart';
import 'package:nimvello_desktop/src/permissions/windows.dart';
import 'package:nimvello_desktop/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:win32/win32.dart';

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
  group('OsPermissionsX & FakeOsPermissions', () {
    test('checkAll returns unmodifiable map for all or subset', () async {
      final os = FakeOsPermissions(
        statuses: {
          OsPermission.microphone: OsPermissionStatus.granted,
          OsPermission.accessibility: OsPermissionStatus.restricted,
          OsPermission.inputMonitoring: OsPermissionStatus.denied,
        },
      );

      final all = await os.checkAll();
      expect(all, {
        OsPermission.microphone: OsPermissionStatus.granted,
        OsPermission.accessibility: OsPermissionStatus.restricted,
        OsPermission.inputMonitoring: OsPermissionStatus.denied,
      });
      expect(all[OsPermission.microphone]!.isGranted, isTrue);
      expect(
        () => all[OsPermission.microphone] = OsPermissionStatus.denied,
        throwsUnsupportedError,
      );

      final subset = await os.checkAll([OsPermission.microphone]);
      expect(subset.keys, [OsPermission.microphone]);
    });

    test('requestOrOpenSettings opens settings only on denial', () async {
      final os = FakeOsPermissions(
        requestOutcomes: {
          OsPermission.accessibility: OsPermissionStatus.denied,
        },
      );

      expect(
        await os.requestOrOpenSettings(OsPermission.microphone),
        OsPermissionStatus.granted,
      );
      expect(os.openedSettingsFor, isEmpty);

      expect(
        await os.requestOrOpenSettings(OsPermission.accessibility),
        OsPermissionStatus.denied,
      );
      expect(os.openedSettingsFor, [OsPermission.accessibility]);
    });

    test('simulates an unsupported platform and a failing one', () async {
      final os = FakeOsPermissions(supported: false);
      expect(
        await os.requestOrOpenSettings(OsPermission.microphone),
        OsPermissionStatus.unsupported,
      );
      expect(await os.openSettings(OsPermission.microphone), isFalse);

      os.fails = true;
      await expectLater(
        os.check(OsPermission.microphone),
        throwsA(isA<OsPermissionException>()),
      );
    });

    test('fails only to open the settings of a denied permission', () async {
      final os = FakeOsPermissions(
        requestOutcomes: {OsPermission.microphone: OsPermissionStatus.denied},
        openSettingsFails: true,
      );

      expect(
        await os.request(OsPermission.microphone),
        OsPermissionStatus.denied,
      );
      await expectLater(
        os.requestOrOpenSettings(OsPermission.microphone),
        throwsA(isA<OsPermissionException>()),
      );
      expect(os.openedSettingsFor, [OsPermission.microphone]);
    });

    test('is a plugin that registers itself as OsPermissions', () async {
      final os = FakeOsPermissions();
      await os.register(const NimvelloContext(_TestConfig()));
      expect(NimvelloDesktop.osPermissions, same(os));
      Get.reset();
    });
  });

  group('UnsupportedOsPermissions', () {
    test('returns unsupported and false for all operations', () async {
      const port = UnsupportedOsPermissions();
      for (final permission in OsPermission.values) {
        expect(await port.check(permission), OsPermissionStatus.unsupported);
        expect(await port.request(permission), OsPermissionStatus.unsupported);
        expect(await port.openSettings(permission), isFalse);
      }
    });
  });

  group('OsPermissionsAdapter', () {
    test('routes to macOS, Windows, or unsupported fallback', () async {
      final macos = FakeOsPermissions(
        statuses: {OsPermission.microphone: OsPermissionStatus.restricted},
      );
      final windows = FakeOsPermissions(
        statuses: {OsPermission.microphone: OsPermissionStatus.granted},
      );

      final macAdapter = OsPermissionsAdapter(
        macos: macos,
        windows: windows,
        isMacOs: true,
        isWindows: false,
      );
      expect(
        await macAdapter.check(OsPermission.microphone),
        OsPermissionStatus.restricted,
      );
      expect(macos.checkedPermissions, [OsPermission.microphone]);
      expect(windows.checkedPermissions, isEmpty);

      final winAdapter = OsPermissionsAdapter(
        macos: macos,
        windows: windows,
        isMacOs: false,
        isWindows: true,
      );
      expect(
        await winAdapter.check(OsPermission.microphone),
        OsPermissionStatus.granted,
      );
      expect(windows.checkedPermissions, [OsPermission.microphone]);

      final linuxAdapter = OsPermissionsAdapter(
        macos: macos,
        windows: windows,
        isMacOs: false,
        isWindows: false,
      );
      expect(
        await linuxAdapter.check(OsPermission.microphone),
        OsPermissionStatus.unsupported,
      );
      expect(
        await linuxAdapter.request(OsPermission.accessibility),
        OsPermissionStatus.unsupported,
      );
      expect(
        await linuxAdapter.openSettings(OsPermission.inputMonitoring),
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
        await adapter.check(OsPermission.microphone),
        OsPermissionStatus.unsupported,
      );
      expect(
        await adapter.request(OsPermission.microphone),
        OsPermissionStatus.unsupported,
      );
      expect(await adapter.openSettings(OsPermission.microphone), isFalse);
    });

    test('checks microphone privacy ConsentStore across hives', () async {
      final driver = _FakeWindowsDriver();
      final adapter = WindowsPermissionAdapter(
        driver: driver,
        isWindowsOverride: true,
      );

      // Default / Allow -> granted
      expect(
        await adapter.check(OsPermission.microphone),
        OsPermissionStatus.granted,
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
        await adapter.check(OsPermission.microphone),
        OsPermissionStatus.granted,
      );

      // NonPackaged Deny -> denied
      driver.setValue(
        WindowsRegistryHive.currentUser,
        nonPackagedMicKey,
        'Value',
        ' Deny ',
      );
      expect(
        await adapter.check(OsPermission.microphone),
        OsPermissionStatus.denied,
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
        await adapter.check(OsPermission.microphone),
        OsPermissionStatus.denied,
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
        await adapter.check(OsPermission.microphone),
        OsPermissionStatus.denied,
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
          await adapter.check(OsPermission.accessibility),
          OsPermissionStatus.granted,
        );
        expect(
          await adapter.check(OsPermission.inputMonitoring),
          OsPermissionStatus.granted,
        );
        expect(
          await adapter.request(OsPermission.accessibility),
          OsPermissionStatus.granted,
        );
        expect(
          await adapter.request(OsPermission.inputMonitoring),
          OsPermissionStatus.granted,
        );
      },
    );

    test('opens expected ms-settings URIs and handles errors', () async {
      final driver = _FakeWindowsDriver();
      final adapter = WindowsPermissionAdapter(
        driver: driver,
        isWindowsOverride: true,
      );

      expect(await adapter.openSettings(OsPermission.microphone), isTrue);
      expect(await adapter.openSettings(OsPermission.accessibility), isTrue);
      expect(await adapter.openSettings(OsPermission.inputMonitoring), isTrue);
      expect(driver.openedUris, [
        WindowsPermissionAdapter.microphoneSettingsUri,
        WindowsPermissionAdapter.accessibilitySettingsUri,
        WindowsPermissionAdapter.inputMonitoringSettingsUri,
      ]);

      driver.openResult = false;
      await expectLater(
        adapter.openSettings(OsPermission.microphone),
        throwsA(isA<OsPermissionException>()),
      );

      driver.throwOnRead = true;
      await expectLater(
        adapter.check(OsPermission.microphone),
        throwsA(
          isA<OsPermissionException>().having(
            (e) => e.cause,
            'cause',
            isA<StateError>(),
          ),
        ),
      );

      driver.throwOnOpen = true;
      await expectLater(
        adapter.openSettings(OsPermission.microphone),
        throwsA(isA<OsPermissionException>()),
      );
    });

    test(
      'live Win32 registry check runs without throwing on Windows host',
      () async {
        final adapter = WindowsPermissionAdapter();
        final mic = await adapter.check(OsPermission.microphone);
        final ax = await adapter.check(OsPermission.accessibility);
        final input = await adapter.check(OsPermission.inputMonitoring);

        expect(
          mic,
          anyOf(OsPermissionStatus.granted, OsPermissionStatus.denied),
        );
        expect(ax, OsPermissionStatus.granted);
        expect(input, OsPermissionStatus.granted);
      },
      skip: !Platform.isWindows,
    );
  });

  group('Win32PermissionDriver', () {
    WindowsPermissionAdapter adapter({
      WIN32_ERROR open = ERROR_SUCCESS,
      WIN32_ERROR query = ERROR_SUCCESS,
      void Function()? onClose,
    }) => WindowsPermissionAdapter(
      isWindowsOverride: true,
      driver: Win32PermissionDriver(
        openKey: (_, _, _, _, _) => open,
        queryValue: (_, _, _, _, _) => query,
        closeKey: (_) {
          onClose?.call();
          return ERROR_SUCCESS;
        },
      ),
    );

    test('reads a missing key or value as no denial', () async {
      for (final missing in [ERROR_FILE_NOT_FOUND, ERROR_PATH_NOT_FOUND]) {
        expect(
          await adapter(open: missing).check(OsPermission.microphone),
          OsPermissionStatus.granted,
        );
        expect(
          await adapter(query: missing).check(OsPermission.microphone),
          OsPermissionStatus.granted,
        );
      }
    });

    test('fails when the registry cannot be read', () async {
      var closed = 0;
      for (final denied in [
        adapter(open: ERROR_ACCESS_DENIED),
        adapter(query: ERROR_ACCESS_DENIED, onClose: () => closed++),
      ]) {
        await expectLater(
          denied.check(OsPermission.microphone),
          throwsA(
            isA<OsPermissionException>().having(
              (e) => e.cause,
              'cause',
              isA<WindowsException>(),
            ),
          ),
        );
      }
      expect(closed, 1);
    });
  });

  group('MacOsPermissionAdapter', () {
    test('returns unsupported when not running on macOS', () async {
      final driver = _FakeMacOsDriver();
      final adapter = MacOsPermissionAdapter(
        driver: driver,
        isMacOsOverride: false,
      );
      expect(
        await adapter.check(OsPermission.microphone),
        OsPermissionStatus.unsupported,
      );
      expect(
        await adapter.request(OsPermission.accessibility),
        OsPermissionStatus.unsupported,
      );
      expect(await adapter.openSettings(OsPermission.inputMonitoring), isFalse);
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
          await adapter.check(OsPermission.microphone),
          OsPermissionStatus.notDetermined,
        );

        driver.micStatus = MacOsAvAuthorizationStatus.restricted;
        expect(
          await adapter.check(OsPermission.microphone),
          OsPermissionStatus.restricted,
        );

        driver.micStatus = MacOsAvAuthorizationStatus.denied;
        expect(
          await adapter.check(OsPermission.microphone),
          OsPermissionStatus.denied,
        );

        driver.micStatus = MacOsAvAuthorizationStatus.authorized;
        expect(
          await adapter.check(OsPermission.microphone),
          OsPermissionStatus.granted,
        );

        driver.micStatus = MacOsAvAuthorizationStatus.unknown;
        expect(
          await adapter.check(OsPermission.microphone),
          OsPermissionStatus.unsupported,
        );

        driver.micRequestResult = true;
        expect(
          await adapter.request(OsPermission.microphone),
          OsPermissionStatus.granted,
        );

        driver.micRequestResult = false;
        driver.micStatus = MacOsAvAuthorizationStatus.restricted;
        expect(
          await adapter.request(OsPermission.microphone),
          OsPermissionStatus.restricted,
        );

        driver.micRequestResult = null;
        expect(
          await adapter.request(OsPermission.microphone),
          OsPermissionStatus.unsupported,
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
        await adapter.check(OsPermission.accessibility),
        OsPermissionStatus.denied,
      );
      driver.accessibilityRequestResult = true;
      expect(
        await adapter.request(OsPermission.accessibility),
        OsPermissionStatus.granted,
      );

      driver.inputMonitoringStatus = false;
      expect(
        await adapter.check(OsPermission.inputMonitoring),
        OsPermissionStatus.denied,
      );
      driver.inputMonitoringRequestResult = false;
      expect(
        await adapter.request(OsPermission.inputMonitoring),
        OsPermissionStatus.denied,
      );

      driver.inputMonitoringStatus = null;
      expect(
        await adapter.check(OsPermission.inputMonitoring),
        OsPermissionStatus.unsupported,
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

        expect(await adapter.openSettings(OsPermission.microphone), isTrue);
        expect(await adapter.openSettings(OsPermission.accessibility), isTrue);
        expect(
          await adapter.openSettings(OsPermission.inputMonitoring),
          isTrue,
        );
        expect(driver.openedUrls, [
          MacOsPermissionAdapter.microphoneSettingsUrl,
          MacOsPermissionAdapter.accessibilitySettingsUrl,
          MacOsPermissionAdapter.inputMonitoringSettingsUrl,
        ]);

        driver.openResult = false;
        await expectLater(
          adapter.openSettings(OsPermission.microphone),
          throwsA(isA<OsPermissionException>()),
        );

        driver.throwOnCall = true;
        for (final call in [
          () => adapter.check(OsPermission.microphone),
          () => adapter.request(OsPermission.accessibility),
          () => adapter.openSettings(OsPermission.microphone),
        ]) {
          await expectLater(call(), throwsA(isA<OsPermissionException>()));
        }
      },
    );
  });

  group('NimvelloDesktopPlugin & NimvelloDesktop.osPermissions', () {
    tearDown(() => Get.reset());

    test('registers OsPermissions on NimvelloDesktop facade', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      SharedPreferences.setMockInitialValues({});
      Get.testMode = true;
      final fakePermissions = FakeOsPermissions(
        statuses: {
          OsPermission.microphone: OsPermissionStatus.granted,
          OsPermission.accessibility: OsPermissionStatus.denied,
        },
      );
      final plugin = NimvelloDesktopPlugin(
        config: const DesktopConfig(
          appId: 'com.test.permissions',
          appName: 'Permissions Test',
          singleInstance: false,
          persistWindowBounds: false,
        ),
        osPermissions: fakePermissions,
      );

      await plugin.register(const NimvelloContext(_TestConfig()));

      expect(
        await NimvelloDesktop.osPermissions.check(OsPermission.microphone),
        OsPermissionStatus.granted,
      );
      expect(
        await NimvelloDesktop.osPermissions.check(OsPermission.accessibility),
        OsPermissionStatus.denied,
      );
      await NimvelloDesktop.service.dispose();
    });
  });
}
