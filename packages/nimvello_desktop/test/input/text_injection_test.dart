import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:nimvello_desktop/nimvello_desktop.dart';
import 'package:nimvello_desktop/testing.dart';

void main() {
  group('ForegroundTarget', () {
    test('supports value equality, hashCode, and toString', () {
      const a = ForegroundTarget(
        processId: 4242,
        windowHandle: 0x1234,
        appName: 'Code.exe',
        bundleId: 'com.microsoft.VSCode',
        processPath: r'C:\Program Files\VSCode\Code.exe',
        windowTitle: 'main.dart',
        windowClass: 'Chrome_WidgetWin_1',
        isCurrentApp: false,
      );
      const b = ForegroundTarget(
        processId: 4242,
        windowHandle: 0x1234,
        appName: 'Code.exe',
        bundleId: 'com.microsoft.VSCode',
        processPath: r'C:\Program Files\VSCode\Code.exe',
        windowTitle: 'main.dart',
        windowClass: 'Chrome_WidgetWin_1',
        isCurrentApp: false,
      );
      const c = ForegroundTarget(
        processId: 9999,
        appName: 'Other',
        isCurrentApp: true,
      );

      expect(a, equals(b));
      expect(a.hashCode, equals(b.hashCode));
      expect(a, isNot(equals(c)));
      expect(a.toString(), contains('Code.exe'));
      expect(a.toString(), contains('4242'));
    });
  });

  group('ClipboardSnapshot & ClipboardEntry', () {
    test('defensively copies bytes and tracks isEmpty', () {
      final raw = Uint8List.fromList([1, 2, 3]);
      final entry = ClipboardEntry(
        formatId: 13,
        formatName: 'CF_UNICODETEXT',
        bytes: raw,
      );
      raw[0] = 99;
      expect(entry.bytes, equals(Uint8List.fromList([1, 2, 3])));

      final empty = ClipboardSnapshot();
      expect(empty.isEmpty, isTrue);

      final populated = ClipboardSnapshot(
        plainText: 'hello',
        entries: [entry],
        sequenceNumber: 7,
      );
      expect(populated.isEmpty, isFalse);
      expect(populated.entries, hasLength(1));
      expect(populated.toString(), contains('entries: 1'));
    });

    test('supports value equality across entries', () {
      final a = ClipboardSnapshot(
        plainText: 'hi',
        entries: [
          ClipboardEntry(
            formatId: 1,
            formatName: 'text/plain',
            bytes: Uint8List.fromList([104, 105]),
          ),
        ],
        sequenceNumber: 3,
      );
      final b = ClipboardSnapshot(
        plainText: 'hi',
        entries: [
          ClipboardEntry(
            formatId: 1,
            formatName: 'text/plain',
            bytes: Uint8List.fromList([104, 105]),
          ),
        ],
        sequenceNumber: 3,
      );
      expect(a, equals(b));
      expect(a.hashCode, equals(b.hashCode));
    });
  });

  group('SecureFieldCheck', () {
    test('exposes isSecure, isAvailable, equality, and toString', () {
      const standard = SecureFieldCheck(
        status: SecureFieldStatus.standard,
        controlType: 'Edit',
      );
      const secure = SecureFieldCheck(
        status: SecureFieldStatus.secure,
        controlType: 'AXSecureTextField',
      );
      const unavailable = SecureFieldCheck(
        status: SecureFieldStatus.unavailable,
        reason: 'Accessibility denied',
      );

      expect(standard.isSecure, isFalse);
      expect(standard.isAvailable, isTrue);
      expect(secure.isSecure, isTrue);
      expect(secure.isAvailable, isTrue);
      expect(unavailable.isSecure, isFalse);
      expect(unavailable.isAvailable, isFalse);
      expect(
        secure,
        equals(
          const SecureFieldCheck(
            status: SecureFieldStatus.secure,
            controlType: 'AXSecureTextField',
          ),
        ),
      );
      expect(unavailable.toString(), contains('Accessibility denied'));
    });
  });

  group('Fake testing doubles', () {
    test('FakeForegroundAppPort tracks calls and degradation', () async {
      final port = FakeForegroundAppPort()
        ..appForeground = true
        ..target = const ForegroundTarget(
          processId: 123,
          appName: 'Notes',
          isCurrentApp: true,
        );

      expect(await port.isAppForeground(), isTrue);
      expect((await port.captureTarget())?.appName, equals('Notes'));
      expect(port.isAppForegroundCalls, equals(1));
      expect(port.captureTargetCalls, equals(1));

      port.supported = false;
      expect(await port.isAppForeground(), isFalse);
      expect(await port.captureTarget(), isNull);
    });

    test(
      'FakeClipboardPastePort snapshots and restores multi-format state',
      () async {
        final htmlBytes = Uint8List.fromList(utf8.encode('<b>prior</b>'));
        final port = FakeClipboardPastePort(
          plainText: 'prior',
          sequenceNumber: 10,
          entries: [
            ClipboardEntry(
              formatId: 49354,
              formatName: 'HTML Format',
              bytes: htmlBytes,
            ),
          ],
        );

        final snap = await port.snapshot();
        final seq = await port.writeText('temporary');
        expect(seq, equals(11));
        expect(await port.readText(), equals('temporary'));
        expect(port.entries, hasLength(1));

        final restored = await port.restore(snap, expectedSequenceNumber: seq);
        expect(restored, isTrue);
        expect(await port.readText(), equals('prior'));
        expect(port.entries.single.formatName, equals('HTML Format'));
        expect(port.entries.single.bytes, equals(htmlBytes));
      },
    );

    test(
      'FakeClipboardPastePort skips restore if externally modified',
      () async {
        final port = FakeClipboardPastePort(plainText: 'initial');
        final snap = await port.snapshot();
        final seq = await port.writeText('injected');
        port.simulateExternalWrite('user copied something else');

        final restored = await port.restore(snap, expectedSequenceNumber: seq);
        expect(restored, isFalse);
        expect(await port.readText(), equals('user copied something else'));
      },
    );
  });

  group('TextInjector', () {
    late FakeForegroundAppPort foreground;
    late FakeClipboardPastePort clipboard;
    late FakeTextInjectionPort textInjection;
    late FakeSecureFieldGuardPort secureField;
    late List<Duration> recordedDelays;
    late TextInjector injector;

    setUp(() {
      foreground = FakeForegroundAppPort()
        ..appForeground = false
        ..target = const ForegroundTarget(
          processId: 555,
          appName: 'TextEdit',
          bundleId: 'com.apple.TextEdit',
          windowTitle: 'Untitled',
        );
      clipboard = FakeClipboardPastePort(
        plainText: 'original clipboard',
        sequenceNumber: 1,
        entries: [
          ClipboardEntry(
            formatId: 13,
            formatName: 'CF_UNICODETEXT',
            bytes: Uint8List.fromList([1, 2]),
          ),
          ClipboardEntry(
            formatId: 50000,
            formatName: 'public.rtf',
            bytes: Uint8List.fromList([3, 4, 5]),
          ),
        ],
      );
      textInjection = FakeTextInjectionPort();
      secureField = FakeSecureFieldGuardPort();
      recordedDelays = [];
      injector = TextInjector(
        foreground: foreground,
        clipboard: clipboard,
        textInjection: textInjection,
        secureField: secureField,
        delay: (duration) async {
          recordedDelays.add(duration);
        },
      );
    });

    test('inert instance degrades safely without throwing', () async {
      const inert = TextInjector.inert();
      expect(await inert.isAppForeground(), isFalse);
      expect(await inert.captureTarget(), isNull);
      expect(await inert.isSecureFieldFocused(), isFalse);
      final field = await inert.checkFocusedField();
      expect(field.status, SecureFieldStatus.unavailable);

      final paste = await inert.pastePreservingClipboard('hello');
      expect(paste.outcome, TextInjectionOutcome.failed);
      expect(paste.succeeded, isFalse);

      final typed = await inert.typeText('hello');
      expect(typed.outcome, TextInjectionOutcome.failed);
      expect(typed.succeeded, isFalse);
    });

    test(
      'clipboard-preserving paste snapshots, pastes, delays, and restores',
      () async {
        String? clipboardDuringPaste;
        textInjection.onPasteShortcut = () {
          clipboardDuringPaste = clipboard.plainText;
        };

        final result = await injector.pastePreservingClipboard(
          'Injected payload 🚀',
          clipboardRestoreDelay: const Duration(milliseconds: 120),
        );

        expect(result.succeeded, isTrue);
        expect(result.outcome, TextInjectionOutcome.injected);
        expect(result.clipboardRestored, isTrue);
        expect(result.secureFieldCheck?.status, SecureFieldStatus.standard);

        expect(clipboardDuringPaste, equals('Injected payload 🚀'));
        expect(await clipboard.readText(), equals('original clipboard'));
        expect(clipboard.entries, hasLength(2));
        expect(clipboard.entries[1].formatName, equals('public.rtf'));
        expect(recordedDelays, equals([const Duration(milliseconds: 120)]));
        expect(
          textInjection.operations,
          equals(['waitForModifiers', 'pasteShortcut']),
        );
        // After the modifier wait, and again right before the shortcut.
        expect(secureField.checkCalls, equals(2));
      },
    );

    test(
      'does not clobber clipboard if modified externally before restore',
      () async {
        textInjection.onPasteShortcut = () {
          clipboard.simulateExternalWrite('user copied during delay');
        };

        final result = await injector.pastePreservingClipboard('temp');
        expect(result.succeeded, isTrue);
        expect(result.clipboardRestored, isFalse);
        expect(await clipboard.readText(), equals('user copied during delay'));
      },
    );

    test(
      'restores clipboard even when paste shortcut fails or throws',
      () async {
        textInjection.pasteSuccess = false;
        final failedResult = await injector.pastePreservingClipboard('temp');
        expect(failedResult.outcome, TextInjectionOutcome.failed);
        expect(failedResult.clipboardRestored, isTrue);
        expect(await clipboard.readText(), equals('original clipboard'));
        expect(recordedDelays, isEmpty);

        textInjection
          ..pasteSuccess = true
          ..throwOnPaste = true;
        final thrownResult = await injector.pastePreservingClipboard('temp');
        expect(thrownResult.outcome, TextInjectionOutcome.failed);
        expect(thrownResult.clipboardRestored, isTrue);
        expect(
          thrownResult.error,
          contains('Simulated paste shortcut failure'),
        );
        expect(await clipboard.readText(), equals('original clipboard'));
      },
    );

    test(
      'blocks paste and typing when secure/password field is focused',
      () async {
        secureField
          ..status = SecureFieldStatus.secure
          ..controlType = 'AXSecureTextField';

        final pasteResult = await injector.pastePreservingClipboard('secret');
        expect(pasteResult.outcome, TextInjectionOutcome.blockedSecureField);
        expect(pasteResult.blocked, isTrue);
        expect(pasteResult.succeeded, isFalse);
        expect(pasteResult.secureFieldCheck?.isSecure, isTrue);
        expect(clipboard.writeCalls, equals(0));
        expect(textInjection.pasteShortcutCalls, equals(0));

        final typeResult = await injector.typeText('secret');
        expect(typeResult.outcome, TextInjectionOutcome.blockedSecureField);
        expect(textInjection.typedTexts, isEmpty);
      },
    );

    test(
      'allows injection into secure field when blockSecureField is false',
      () async {
        secureField.status = SecureFieldStatus.secure;

        final result = await injector.pastePreservingClipboard(
          'allowed',
          blockSecureField: false,
        );
        expect(result.succeeded, isTrue);
        expect(secureField.checkCalls, equals(0));
      },
    );

    test(
      'blocks injection when blockIfAppForeground is true and app owns focus',
      () async {
        foreground
          ..appForeground = true
          ..target = const ForegroundTarget(
            processId: 99,
            appName: 'MyApp',
            isCurrentApp: true,
          );

        final result = await injector.pastePreservingClipboard(
          'hello',
          blockIfAppForeground: true,
        );
        expect(result.outcome, TextInjectionOutcome.blockedForegroundApp);
        expect(result.blocked, isTrue);
        expect(result.foregroundTarget?.appName, equals('MyApp'));
        expect(clipboard.writeCalls, equals(0));
        expect(textInjection.pasteShortcutCalls, equals(0));
      },
    );

    test('aborts cleanly when held modifier keys do not release', () async {
      textInjection.modifiersReleased = false;

      final pasteResult = await injector.pastePreservingClipboard('hello');
      expect(pasteResult.outcome, TextInjectionOutcome.modifiersStillHeld);
      expect(clipboard.snapshotCalls, equals(0));
      expect(textInjection.pasteShortcutCalls, equals(0));

      final typeResult = await injector.typeText('hello');
      expect(typeResult.outcome, TextInjectionOutcome.modifiersStillHeld);
      expect(textInjection.typedTexts, isEmpty);
    });

    test(
      'unicodeTyping injects Unicode text without touching clipboard',
      () async {
        final result = await injector.injectText(
          'Héllo 世界 🎉',
          mode: TextInjectionMode.unicodeTyping,
        );
        expect(result.succeeded, isTrue);
        expect(textInjection.typedTexts, equals(['Héllo 世界 🎉']));
        expect(clipboard.snapshotCalls, equals(0));
        expect(clipboard.writeCalls, equals(0));
        expect(
          textInjection.operations,
          equals(['waitForModifiers', 'typeText:Héllo 世界 🎉']),
        );
      },
    );

    test('returns failed when typeText returns false or throws', () async {
      textInjection.typeSuccess = false;
      final falseResult = await injector.typeText('abc');
      expect(falseResult.outcome, TextInjectionOutcome.failed);

      textInjection
        ..typeSuccess = true
        ..throwOnType = true;
      final throwResult = await injector.typeText('abc');
      expect(throwResult.outcome, TextInjectionOutcome.failed);
      expect(throwResult.error, contains('Simulated Unicode typing failure'));
    });
  });

  group('Coordinator and NimvelloDesktop facade integration', () {
    tearDown(Get.reset);

    test(
      'coordinator reports input capabilities and exposes textInjector',
      () async {
        final foreground = FakeForegroundAppPort()..appForeground = true;
        final clipboard = FakeClipboardPastePort(plainText: 'before');
        final textInjection = FakeTextInjectionPort();
        final secureField = FakeSecureFieldGuardPort();

        final coordinator = DesktopCoordinator(
          config: const DesktopConfig(
            appId: 'com.test.app',
            appName: 'Test',
            singleInstance: false,
          ),
          window: FakeWindowPort(),
          foreground: foreground,
          clipboard: clipboard,
          textInjection: textInjection,
          secureField: secureField,
        );

        await coordinator.initialize();
        expect(coordinator.capabilities.foregroundDetection, isTrue);
        expect(coordinator.capabilities.clipboardPaste, isTrue);
        expect(coordinator.capabilities.textInjection, isTrue);
        expect(coordinator.capabilities.secureFieldGuard, isTrue);

        await coordinator.setTitleBarTheme(null);
        expect(coordinator.capabilities.foregroundDetection, isTrue);
        expect(coordinator.capabilities.secureFieldGuard, isTrue);

        Get.put<DesktopService>(coordinator);
        expect(await NimvelloDesktop.isAppForeground(), isTrue);
        expect(await NimvelloDesktop.isSecureFieldFocused(), isFalse);
        final pasteResult = await NimvelloDesktop.pastePreservingClipboard(
          'hello',
          clipboardRestoreDelay: Duration.zero,
        );
        expect(pasteResult.succeeded, isTrue);
        expect(pasteResult.clipboardRestored, isTrue);
        expect(await clipboard.readText(), equals('before'));

        await coordinator.dispose();
      },
    );

    test(
      'macOS adapters degrade safely when invoked on non-macOS hosts',
      () async {
        if (Platform.isMacOS) return;

        const fg = MacosForegroundAppAdapter();
        const cb = MacosClipboardPasteAdapter();
        const ti = MacosTextInjectionAdapter();
        const sf = MacosSecureFieldGuardAdapter();

        expect(await fg.isAppForeground(), isFalse);
        expect(await fg.captureTarget(), isNull);
        expect(await cb.readText(), isNull);
        expect(await cb.writeText('x'), isNull);
        expect((await cb.snapshot()).isEmpty, isTrue);
        expect(await cb.restore(ClipboardSnapshot()), isFalse);
        expect(await ti.waitForModifiersRelease(), isFalse);
        expect(await ti.sendPasteShortcut(), isFalse);
        expect(await ti.typeText('x'), isFalse);
        expect(
          (await sf.checkFocusedField()).status,
          SecureFieldStatus.unavailable,
        );
      },
    );

    test(
      'Windows adapters execute read-only Win32/UIA inspection cleanly',
      () async {
        const fg = Win32ForegroundAppAdapter();
        const cb = Win32ClipboardPasteAdapter();
        const ti = Win32TextInjectionAdapter();
        const sf = Win32SecureFieldGuardAdapter();

        // Read-only calls: safe on the live Windows session without mutating
        // user clipboard or dispatching keystrokes.
        await fg.isAppForeground();
        await fg.captureTarget();
        await cb.readText();
        await cb.snapshot();
        expect(await ti.typeText(''), isTrue);
        final check = await sf.checkFocusedField();
        expect(check.status, isIn(SecureFieldStatus.values));
      },
      skip: !Platform.isWindows,
    );
  });
}
