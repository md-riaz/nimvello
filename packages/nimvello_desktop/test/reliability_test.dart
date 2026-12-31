import 'dart:async';
import 'dart:ui';

import 'package:flutter/foundation.dart' show TargetPlatform;
import 'package:flutter_test/flutter_test.dart';
// Only the barrel: OverlayWindowSurface must be implementable from it.
import 'package:nimvello_desktop/nimvello_desktop.dart';
import 'package:nimvello_desktop/testing.dart';

class _GatedSurface implements OverlayWindowSurface {
  final Completer<bool> gate = Completer<bool>();
  bool attached = false;
  bool disposed = false;
  bool visible = false;
  int attachCalls = 0;
  int showCalls = 0;

  @override
  bool get isAttached => attached && !disposed;

  @override
  Future<bool> attach() async {
    attachCalls++;
    return attached = await gate.future;
  }

  @override
  List<Rect> getWorkAreas() => const [];

  @override
  void setBounds(Rect bounds) {}

  @override
  void applyPlatformBehavior(OverlayHudState state) {}

  @override
  void renderState(OverlayHudState state, Rect bounds) {}

  @override
  void showInactive() {
    showCalls++;
    visible = true;
  }

  @override
  void hide() => visible = false;

  @override
  void dispose() {
    disposed = true;
    visible = false;
  }
}

class _SlowCloseWindowPort extends FakeWindowPort {
  int closeCalls = 0;
  bool failClose = false;

  @override
  Future<void> close() async {
    closeCalls++;
    await Future<void>.delayed(Duration.zero);
    if (failClose) throw StateError('close failed');
    await super.close();
  }
}

class _HookedTextPort extends FakeTextInjectionPort {
  void Function()? onWait;

  @override
  Future<bool> waitForModifiersRelease({
    Duration timeout = const Duration(seconds: 2),
    Duration pollInterval = const Duration(milliseconds: 15),
  }) {
    onWait?.call();
    return super.waitForModifiersRelease(
      timeout: timeout,
      pollInterval: pollInterval,
    );
  }
}

class _HookedClipboard extends FakeClipboardPastePort {
  _HookedClipboard() : super(plainText: 'original', sequenceNumber: 1);

  bool failOnSnapshot = false;
  void Function()? onWrite;

  @override
  Future<ClipboardSnapshot> snapshot() async {
    if (failOnSnapshot) throw StateError('snapshot failed');
    return super.snapshot();
  }

  @override
  Future<int?> writeText(String text) async {
    final sequence = await super.writeText(text);
    onWrite?.call();
    return sequence;
  }
}

void main() {
  group('OverlayHudAdapter serializes show, hide, and dispose', () {
    late _GatedSurface surface;
    late OverlayHudAdapter adapter;

    setUp(() async {
      surface = _GatedSurface();
      adapter = OverlayHudAdapter(
        platformOverride: TargetPlatform.windows,
        surface: surface,
      );
      await adapter.setup();
    });

    const state = OverlayHudState(status: 'Working');

    test('hide while attaching leaves the HUD hidden', () async {
      final show = adapter.show(state);
      final hide = adapter.hide();
      surface.gate.complete(true);
      await Future.wait([show, hide]);

      expect(surface.visible, isFalse);
      expect(adapter.isVisible, isFalse);
      expect(adapter.currentState, isNull);
    });

    test(
      'dispose while attaching never shows and releases the window',
      () async {
        final show = adapter.show(state);
        await Future<void>.delayed(Duration.zero);
        final dispose = adapter.dispose();
        surface.gate.complete(true);
        await Future.wait([show, dispose]);

        expect(surface.showCalls, 0);
        expect(surface.disposed, isTrue);
        expect(adapter.isVisible, isFalse);
      },
    );

    test('concurrent shows attach one window', () async {
      final first = adapter.show(state);
      final second = adapter.show(state);
      surface.gate.complete(true);
      await Future.wait([first, second]);

      expect(surface.attachCalls, 1);
      expect(adapter.isVisible, isTrue);
    });

    test('a failed attach does not block later calls', () async {
      final failed = expectLater(adapter.show(state), throwsStateError);
      surface.gate.completeError(StateError('no window'));
      await failed;
      await adapter.hide();
      await adapter.dispose();
    });
  });

  group('DesktopCoordinator.quit re-entrancy', () {
    DesktopCoordinator build(_SlowCloseWindowPort window) => DesktopCoordinator(
      config: const DesktopConfig(appId: 'test', appName: 'Test'),
      window: window,
    );

    test('concurrent calls close the window once', () async {
      final window = _SlowCloseWindowPort();
      final coordinator = build(window);
      await coordinator.initialize();

      await Future.wait([coordinator.quit(), coordinator.quit()]);

      expect(window.closeCalls, 1);
      expect(window.closed, isTrue);
    });

    test('a failed quit can be retried', () async {
      final window = _SlowCloseWindowPort()..failClose = true;
      final coordinator = build(window);
      await coordinator.initialize();

      await expectLater(coordinator.quit(), throwsStateError);
      window.failClose = false;
      await coordinator.quit();

      expect(window.closeCalls, 2);
      expect(window.closed, isTrue);
    });
  });

  group('TextInjector', () {
    late _HookedClipboard clipboard;
    late _HookedTextPort text;
    late FakeSecureFieldGuardPort secureField;
    late TextInjector injector;

    setUp(() {
      clipboard = _HookedClipboard();
      text = _HookedTextPort();
      secureField = FakeSecureFieldGuardPort();
      injector = TextInjector(
        clipboard: clipboard,
        textInjection: text,
        secureField: secureField,
      );
    });

    test('overlapping pastes keep the user clipboard', () async {
      final pasted = <String?>[];
      text.onPasteShortcut = () => pasted.add(clipboard.plainText);

      await Future.wait([
        injector.pastePreservingClipboard(
          'first',
          clipboardRestoreDelay: const Duration(milliseconds: 20),
        ),
        injector.pastePreservingClipboard(
          'second',
          clipboardRestoreDelay: const Duration(milliseconds: 20),
        ),
      ]);

      expect(pasted, ['first', 'second']);
      expect(clipboard.plainText, 'original');
    });

    test(
      'a failing snapshot returns failed and leaves the clipboard',
      () async {
        clipboard.failOnSnapshot = true;

        final result = await injector.pastePreservingClipboard('temp');

        expect(result.outcome, TextInjectionOutcome.failed);
        expect(result.error, contains('snapshot failed'));
        expect(clipboard.writeCalls, 0);
        expect(text.pasteShortcutCalls, 0);

        clipboard.failOnSnapshot = false;
        expect(
          (await injector.pastePreservingClipboard('x')).succeeded,
          isTrue,
        );
      },
    );

    test('a password field focused during the wait blocks typing', () async {
      text.onWait = () => secureField.status = SecureFieldStatus.secure;

      final result = await injector.typeText('secret');

      expect(result.outcome, TextInjectionOutcome.blockedSecureField);
      expect(text.typedTexts, isEmpty);
    });

    test('a password field focused before the shortcut blocks paste', () async {
      clipboard.onWrite = () => secureField.status = SecureFieldStatus.secure;

      final result = await injector.pastePreservingClipboard('secret');

      expect(result.outcome, TextInjectionOutcome.blockedSecureField);
      expect(result.clipboardRestored, isTrue);
      expect(text.pasteShortcutCalls, 0);
      expect(clipboard.plainText, 'original');
    });

    test('unavailable check fails open unless blockUnverifiedField', () async {
      secureField.status = SecureFieldStatus.unavailable;

      expect((await injector.typeText('a')).succeeded, isTrue);
      for (final mode in TextInjectionMode.values) {
        final result = await injector.injectText(
          'b',
          mode: mode,
          blockUnverifiedField: true,
        );
        expect(result.outcome, TextInjectionOutcome.blockedSecureField);
      }
      expect(text.typedTexts, ['a']);
      expect(clipboard.writeCalls, 0);
    });
  });
}
