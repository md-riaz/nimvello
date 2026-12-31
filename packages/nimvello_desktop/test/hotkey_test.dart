import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello_desktop/nimvello_desktop.dart';
import 'package:nimvello_desktop/testing.dart';

void main() {
  late FakeWindowPort window;
  late FakeTrayPort tray;
  late FakeAutoStartPort autoStart;
  late FakeSingleInstancePort singleInstance;
  late FakeLinkPort links;
  late FakePowerPort power;
  late FakeHotkeyPort hotkeys;
  late DateTime clock;

  const pttShortcut = HotkeyShortcut(
    key: HotkeyKey.space,
    modifiers: {HotkeyModifier.control, HotkeyModifier.shift},
  );
  const toggleShortcut = HotkeyShortcut(
    key: HotkeyKey.k,
    modifiers: {HotkeyModifier.alt},
  );

  DesktopCoordinator buildCoordinator({
    DesktopConfig? config,
    bool includeHotkeyPort = true,
  }) {
    return DesktopCoordinator(
      config:
          config ??
          const DesktopConfig(
            appId: 'com.test.app',
            appName: 'Test',
            tray: TrayConfig(iconAsset: 'assets/icon.ico'),
            closeToTray: true,
          ),
      window: window,
      tray: tray,
      autoStart: autoStart,
      singleInstance: singleInstance,
      links: links,
      power: power,
      hotkeys: includeHotkeyPort ? hotkeys : null,
      now: () => clock,
    );
  }

  setUp(() {
    window = FakeWindowPort();
    tray = FakeTrayPort();
    autoStart = FakeAutoStartPort();
    singleInstance = FakeSingleInstancePort();
    links = FakeLinkPort();
    power = FakePowerPort();
    hotkeys = FakeHotkeyPort();
    clock = DateTime(2025, 1, 1);
  });

  group('HotkeyShortcut and HotkeyDefinition', () {
    test('value equality ignores modifier set order', () {
      final a = HotkeyShortcut(
        key: HotkeyKey.space,
        modifiers: {HotkeyModifier.shift, HotkeyModifier.control},
      );
      const b = HotkeyShortcut(
        key: HotkeyKey.space,
        modifiers: {HotkeyModifier.control, HotkeyModifier.shift},
      );
      expect(a, equals(b));
      expect(a.hashCode, equals(b.hashCode));
      expect(a.toAcceleratorString(), 'Ctrl+Shift+Space');
    });

    test('tryParse parses valid accelerators and rejects malformed ones', () {
      expect(
        HotkeyShortcut.tryParse('ctrl + shift + space'),
        equals(pttShortcut),
      );
      expect(HotkeyShortcut.tryParse('Option+K'), equals(toggleShortcut));
      expect(
        HotkeyShortcut.tryParse('Win+F9'),
        equals(
          const HotkeyShortcut(
            key: HotkeyKey.f9,
            modifiers: {HotkeyModifier.meta},
          ),
        ),
      );
      expect(HotkeyShortcut.tryParse(''), isNull);
      expect(HotkeyShortcut.tryParse('Ctrl+Shift'), isNull);
      expect(HotkeyShortcut.tryParse('Ctrl+A+B'), isNull);
      expect(HotkeyShortcut.tryParse('Ctrl+UnknownKey'), isNull);
    });

    test('round-trips through JSON', () {
      const def = HotkeyDefinition(
        id: 'ptt',
        shortcut: pttShortcut,
        mode: HotkeyMode.hold,
      );
      final restored = HotkeyDefinition.fromJson(def.toJson());
      expect(restored, equals(def));
    });
  });

  group('hotkey startup and availability', () {
    test('registers configured hotkeys and reports hotkeysAvailable', () async {
      final coordinator = buildCoordinator(
        config: const DesktopConfig(
          appId: 'com.test.app',
          appName: 'Test',
          hotkeys: [
            HotkeyDefinition(
              id: 'ptt',
              shortcut: pttShortcut,
              mode: HotkeyMode.hold,
            ),
            HotkeyDefinition(id: 'toggle', shortcut: toggleShortcut),
          ],
        ),
      );
      await coordinator.initialize();

      expect(coordinator.capabilities.hotkeysAvailable, isTrue);
      expect(coordinator.capabilities.hotkeyConflicts, isEmpty);
      expect(
        coordinator.registeredHotkeys.keys,
        containsAll(['ptt', 'toggle']),
      );
      expect(hotkeys.registered.keys, containsAll(['ptt', 'toggle']));
    });

    test('degrades gracefully when hotkey port is unsupported', () async {
      hotkeys.supported = false;
      final coordinator = buildCoordinator(
        config: const DesktopConfig(
          appId: 'com.test.app',
          appName: 'Test',
          hotkeys: [HotkeyDefinition(id: 'toggle', shortcut: toggleShortcut)],
        ),
      );
      await coordinator.initialize();

      expect(coordinator.capabilities.hotkeysAvailable, isFalse);
      expect(coordinator.capabilities.problems, contains('hotkeys'));
      expect(coordinator.registeredHotkeys, isEmpty);

      final result = await coordinator.registerHotkey(
        const HotkeyDefinition(id: 'ptt', shortcut: pttShortcut),
      );
      expect(result.status, HotkeyRegistrationStatus.unsupported);
    });

    test('degrades gracefully when no hotkey port is passed', () async {
      final coordinator = buildCoordinator(includeHotkeyPort: false);
      await coordinator.initialize();

      expect(coordinator.capabilities.hotkeysAvailable, isFalse);
      final result = await coordinator.registerHotkey(
        const HotkeyDefinition(id: 'ptt', shortcut: pttShortcut),
      );
      expect(result.status, HotkeyRegistrationStatus.unsupported);
    });
  });

  group('trigger and push-to-talk events', () {
    test('emits hotkeyTriggered without deduplication suppression', () async {
      final coordinator = buildCoordinator(
        config: const DesktopConfig(
          appId: 'com.test.app',
          appName: 'Test',
          hotkeys: [HotkeyDefinition(id: 'toggle', shortcut: toggleShortcut)],
        ),
      );
      await coordinator.initialize();

      final events = <DesktopEvent>[];
      coordinator.events.listen(events.add);

      hotkeys.trigger('toggle');
      hotkeys.trigger('toggle');
      await Future<void>.delayed(Duration.zero);

      expect(events, hasLength(2));
      expect(events[0].type, DesktopEventType.hotkeyTriggered);
      expect(events[0].id, 'toggle');
      expect(events[0].data['shortcut'], 'Alt+K');
      expect(events[1].type, DesktopEventType.hotkeyTriggered);
    });

    test('emits hotkeyPressed and hotkeyReleased for hold mode and suppresses key repeat', () async {
      final coordinator = buildCoordinator(
        config: const DesktopConfig(
          appId: 'com.test.app',
          appName: 'Test',
          hotkeys: [
            HotkeyDefinition(
              id: 'ptt',
              shortcut: pttShortcut,
              mode: HotkeyMode.hold,
            ),
          ],
        ),
      );
      await coordinator.initialize();

      final events = <DesktopEvent>[];
      coordinator.events.listen(events.add);

      // Duplicate press (key repeat) should emit only one hotkeyPressed.
      hotkeys.press('ptt');
      hotkeys.press('ptt');
      hotkeys.release('ptt');
      // Duplicate release should be ignored.
      hotkeys.release('ptt');
      // Second press/release cycle within deduplicationWindow still emits.
      hotkeys.press('ptt');
      hotkeys.release('ptt');
      await Future<void>.delayed(Duration.zero);

      expect(events.map((e) => e.type).toList(), [
        DesktopEventType.hotkeyPressed,
        DesktopEventType.hotkeyReleased,
        DesktopEventType.hotkeyPressed,
        DesktopEventType.hotkeyReleased,
      ]);
      expect(events.every((e) => e.id == 'ptt'), isTrue);
    });

    test('ignores mismatched signal kinds for mode', () async {
      final coordinator = buildCoordinator(
        config: const DesktopConfig(
          appId: 'com.test.app',
          appName: 'Test',
          hotkeys: [
            HotkeyDefinition(
              id: 'ptt',
              shortcut: pttShortcut,
              mode: HotkeyMode.hold,
            ),
            HotkeyDefinition(id: 'toggle', shortcut: toggleShortcut),
          ],
        ),
      );
      await coordinator.initialize();

      final events = <DesktopEvent>[];
      coordinator.events.listen(events.add);

      hotkeys.trigger('ptt');
      hotkeys.press('toggle');
      hotkeys.release('toggle');
      await Future<void>.delayed(Duration.zero);

      expect(events, isEmpty);
    });
  });

  group('conflict reporting and dynamic updates', () {
    test(
      'reports external and internal conflicts in capabilities and results',
      () async {
        hotkeys.conflictingShortcuts.add(pttShortcut);
        final coordinator = buildCoordinator(
          config: const DesktopConfig(
            appId: 'com.test.app',
            appName: 'Test',
            hotkeys: [
              HotkeyDefinition(
                id: 'ptt',
                shortcut: pttShortcut,
                mode: HotkeyMode.hold,
              ),
              HotkeyDefinition(id: 'toggle', shortcut: toggleShortcut),
            ],
          ),
        );
        await coordinator.initialize();

        expect(coordinator.capabilities.hotkeysAvailable, isTrue);
        expect(coordinator.capabilities.hotkeyConflicts, contains('ptt'));
        expect(coordinator.registeredHotkeys, contains('toggle'));
        expect(coordinator.registeredHotkeys, isNot(contains('ptt')));

        // Internal conflict with 'toggle'
        final dupResult = await coordinator.registerHotkey(
          const HotkeyDefinition(id: 'other', shortcut: toggleShortcut),
        );
        expect(dupResult.isConflict, isTrue);
        expect(coordinator.capabilities.hotkeyConflicts, contains('other'));

        // Re-registering 'ptt' on a free shortcut clears its conflict.
        const freeShortcut = HotkeyShortcut(key: HotkeyKey.f9);
        final okResult = await coordinator.registerHotkey(
          const HotkeyDefinition(
            id: 'ptt',
            shortcut: freeShortcut,
            mode: HotkeyMode.hold,
          ),
        );
        expect(okResult.isRegistered, isTrue);
        expect(
          coordinator.capabilities.hotkeyConflicts,
          isNot(contains('ptt')),
        );

        // Unregistering conflicting 'other' clears its conflict.
        await coordinator.unregisterHotkey('other');
        expect(coordinator.capabilities.hotkeyConflicts, isEmpty);
      },
    );

    test(
      'replacing or unregistering a held hotkey emits cancelled release',
      () async {
        final coordinator = buildCoordinator(
          config: const DesktopConfig(
            appId: 'com.test.app',
            appName: 'Test',
            hotkeys: [
              HotkeyDefinition(
                id: 'ptt',
                shortcut: pttShortcut,
                mode: HotkeyMode.hold,
              ),
            ],
          ),
        );
        await coordinator.initialize();

        final events = <DesktopEvent>[];
        coordinator.events.listen(events.add);

        hotkeys.press('ptt');
        await Future<void>.delayed(Duration.zero);

        await coordinator.registerHotkey(
          const HotkeyDefinition(
            id: 'ptt',
            shortcut: toggleShortcut,
            mode: HotkeyMode.hold,
          ),
        );
        await Future<void>.delayed(Duration.zero);

        expect(events, hasLength(2));
        expect(events[1].type, DesktopEventType.hotkeyReleased);
        expect(events[1].data['cancelled'], isTrue);
        expect(events[1].data['reason'], 'replaced');
        expect(hotkeys.registered['ptt']?.shortcut, toggleShortcut);
      },
    );

    test('setHotkeys syncs settings changes while preserving unchanged registrations', () async {
      final coordinator = buildCoordinator(
        config: const DesktopConfig(
          appId: 'com.test.app',
          appName: 'Test',
          hotkeys: [
            HotkeyDefinition(
              id: 'ptt',
              shortcut: pttShortcut,
              mode: HotkeyMode.hold,
            ),
            HotkeyDefinition(id: 'toggle', shortcut: toggleShortcut),
          ],
        ),
      );
      await coordinator.initialize();
      hotkeys.unregisteredIds.clear();

      const newShortcut = HotkeyShortcut(key: HotkeyKey.f8);
      final results = await coordinator.setHotkeys([
        const HotkeyDefinition(
          id: 'ptt',
          shortcut: pttShortcut,
          mode: HotkeyMode.hold,
        ),
        const HotkeyDefinition(id: 'capture', shortcut: newShortcut),
      ]);

      expect(results['ptt']?.isRegistered, isTrue);
      expect(results['capture']?.isRegistered, isTrue);
      expect(hotkeys.unregisteredIds, ['toggle']);
      expect(
        coordinator.registeredHotkeys.keys,
        unorderedEquals(['ptt', 'capture']),
      );

      await coordinator.unregisterAllHotkeys();
      expect(coordinator.registeredHotkeys, isEmpty);
      expect(hotkeys.registered, isEmpty);
    });

    test('rejects empty hotkey id cleanly', () async {
      final coordinator = buildCoordinator();
      await coordinator.initialize();

      final result = await coordinator.registerHotkey(
        const HotkeyDefinition(id: ' ', shortcut: toggleShortcut),
      );
      expect(result.status, HotkeyRegistrationStatus.failed);
      expect(coordinator.registeredHotkeys, isEmpty);
    });
  });

  group('lifecycle integration (tray, suspend/resume, quit, dispose)', () {
    test('hiding to tray keeps global hotkeys registered', () async {
      final coordinator = buildCoordinator(
        config: const DesktopConfig(
          appId: 'com.test.app',
          appName: 'Test',
          tray: TrayConfig(iconAsset: 'assets/icon.ico'),
          closeToTray: true,
          hotkeys: [HotkeyDefinition(id: 'toggle', shortcut: toggleShortcut)],
        ),
      );
      await coordinator.initialize();

      window.onCloseRequested?.call();
      await Future<void>.delayed(Duration.zero);

      expect(window.visible, isFalse);
      expect(hotkeys.registered, contains('toggle'));
    });

    test('suspending releases held hotkeys and unregisters; resuming restores them', () async {
      final coordinator = buildCoordinator(
        config: const DesktopConfig(
          appId: 'com.test.app',
          appName: 'Test',
          hotkeys: [
            HotkeyDefinition(
              id: 'ptt',
              shortcut: pttShortcut,
              mode: HotkeyMode.hold,
            ),
            HotkeyDefinition(id: 'toggle', shortcut: toggleShortcut),
          ],
        ),
      );
      await coordinator.initialize();

      final events = <DesktopEvent>[];
      coordinator.events.listen(events.add);

      hotkeys.press('ptt');
      await Future<void>.delayed(Duration.zero);

      power.add(PowerSignal.suspending);
      await Future<void>.delayed(Duration.zero);

      expect(hotkeys.registered, isEmpty);
      expect(coordinator.registeredHotkeys, isEmpty);
      expect(
        events.any(
          (e) =>
              e.type == DesktopEventType.hotkeyReleased &&
              e.id == 'ptt' &&
              e.data['cancelled'] == true &&
              e.data['reason'] == 'suspending',
        ),
        isTrue,
      );

      // Simulate another app grabbing toggleShortcut while asleep.
      hotkeys.conflictingShortcuts.add(toggleShortcut);
      power.add(PowerSignal.resumed);
      await Future<void>.delayed(Duration.zero);

      expect(hotkeys.registered.keys, ['ptt']);
      expect(coordinator.registeredHotkeys.keys, ['ptt']);
      expect(coordinator.capabilities.hotkeyConflicts, contains('toggle'));
    });

    test('quit unregisters all hotkeys and cancels active hold', () async {
      final coordinator = buildCoordinator(
        config: const DesktopConfig(
          appId: 'com.test.app',
          appName: 'Test',
          closeToTray: true,
          tray: TrayConfig(iconAsset: 'assets/icon.ico'),
          hotkeys: [
            HotkeyDefinition(
              id: 'ptt',
              shortcut: pttShortcut,
              mode: HotkeyMode.hold,
            ),
          ],
        ),
      );
      await coordinator.initialize();

      final events = <DesktopEvent>[];
      coordinator.events.listen(events.add);

      hotkeys.press('ptt');
      await Future<void>.delayed(Duration.zero);

      await coordinator.quit();
      expect(hotkeys.registered, isEmpty);
      expect(hotkeys.unregisterAllCalls, greaterThanOrEqualTo(1));
      expect(coordinator.registeredHotkeys, isEmpty);
      expect(events.last.type, DesktopEventType.hotkeyReleased);
      expect(events.last.data['reason'], 'quit');
    });

    test('dispose stops the hotkey port', () async {
      final coordinator = buildCoordinator(
        config: const DesktopConfig(
          appId: 'com.test.app',
          appName: 'Test',
          hotkeys: [HotkeyDefinition(id: 'toggle', shortcut: toggleShortcut)],
        ),
      );
      await coordinator.initialize();
      await coordinator.dispose();

      expect(hotkeys.stopped, isTrue);
      expect(hotkeys.started, isFalse);
      expect(hotkeys.registered, isEmpty);
    });
  });
}
