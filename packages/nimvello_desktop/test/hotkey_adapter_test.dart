import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello_desktop/nimvello_desktop.dart';

void main() {
  group('WindowsHotkeyAdapter', () {
    test('returns unsupported cleanly when off-Windows', () async {
      final adapter = WindowsHotkeyAdapter(isWindowsOverride: false);
      expect(await adapter.start(), isFalse);

      final result = await adapter.register(
        const HotkeyDefinition(
          id: 'ptt',
          shortcut: HotkeyShortcut(
            key: HotkeyKey.f23,
            modifiers: {
              HotkeyModifier.control,
              HotkeyModifier.alt,
              HotkeyModifier.shift,
            },
          ),
          mode: HotkeyMode.hold,
        ),
      );
      expect(result.status, HotkeyRegistrationStatus.unsupported);

      await adapter.unregister('ptt');
      await adapter.unregisterAll();
      await adapter.stop();
    });

    test(
      'registers, detects conflicts, unregisters, and stops cleanly on Windows',
      () async {
        final adapter = WindowsHotkeyAdapter();
        expect(await adapter.start(), isTrue);

        const shortcutA = HotkeyShortcut(
          key: HotkeyKey.f23,
          modifiers: {
            HotkeyModifier.control,
            HotkeyModifier.alt,
            HotkeyModifier.shift,
          },
        );
        const shortcutB = HotkeyShortcut(
          key: HotkeyKey.f22,
          modifiers: {
            HotkeyModifier.control,
            HotkeyModifier.alt,
            HotkeyModifier.shift,
          },
        );

        final first = await adapter.register(
          const HotkeyDefinition(id: 'first', shortcut: shortcutA),
        );
        if (first.isRegistered) {
          final conflict = await adapter.register(
            const HotkeyDefinition(id: 'second', shortcut: shortcutA),
          );
          expect(conflict.status, HotkeyRegistrationStatus.conflict);

          await adapter.unregister('first');
          final reacquired = await adapter.register(
            const HotkeyDefinition(
              id: 'second',
              shortcut: shortcutA,
              mode: HotkeyMode.hold,
            ),
          );
          expect(reacquired.isRegistered, isTrue);
        }

        final holdResult = await adapter.register(
          const HotkeyDefinition(
            id: 'hold',
            shortcut: shortcutB,
            mode: HotkeyMode.hold,
          ),
        );
        expect(
          holdResult.status,
          anyOf(
            HotkeyRegistrationStatus.registered,
            HotkeyRegistrationStatus.conflict,
          ),
        );

        await adapter.unregisterAll();
        await adapter.stop();
      },
      skip: Platform.isWindows ? null : 'Windows-only Win32 hotkey test',
    );
  });
}
