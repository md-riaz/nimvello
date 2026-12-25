import 'dart:isolate';

import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello_desktop/nimvello_desktop.dart';

typedef _Args = ({SendPort sendPort, String className});

// Message kind 0 is "ready" with the window address.
void _silentWorker(_Args args) {
  args.sendPort.send(<Object?>[0, 1]);
  ReceivePort();
}

void _exitingWorker(_Args args) {
  args.sendPort.send(<Object?>[0, 1]);
  Future<void>.delayed(const Duration(milliseconds: 100), Isolate.exit);
  ReceivePort();
}

void _throwingWorker(_Args args) {
  args.sendPort.send(<Object?>[0, 1]);
  Future<void>.delayed(
    const Duration(milliseconds: 100),
    () => throw StateError('worker crashed'),
  );
  ReceivePort();
}

void _neverReadyWorker(_Args args) {
  ReceivePort();
}

WindowsHotkeyAdapter _adapter(
  void Function(_Args) worker, {
  Duration timeout = const Duration(seconds: 30),
}) => WindowsHotkeyAdapter(
  isWindowsOverride: true,
  workerOverride: worker,
  postOverride: (hwnd, command) => (posted: true, error: 0),
  commandTimeout: timeout,
);

const _hotkey = HotkeyDefinition(
  id: 'a',
  shortcut: HotkeyShortcut(key: HotkeyKey.f23),
);

void main() {
  const limit = Timeout(Duration(seconds: 10));

  test('a command without a reply times out', () async {
    final adapter = _adapter(
      _silentWorker,
      timeout: const Duration(milliseconds: 50),
    );
    expect(await adapter.start(), isTrue);

    final result = await adapter.register(_hotkey);

    expect(result.status, HotkeyRegistrationStatus.failed);
    await adapter.unregisterAll();
    await adapter.stop();
  }, timeout: limit);

  test('start times out when the worker never answers', () async {
    final adapter = _adapter(
      _neverReadyWorker,
      timeout: const Duration(milliseconds: 50),
    );
    expect(await adapter.start(), isFalse);
    await adapter.stop();
  }, timeout: limit);

  for (final (name, worker) in [
    ('exits', _exitingWorker),
    ('throws', _throwingWorker),
  ]) {
    test('pending commands fail when the worker $name', () async {
      final adapter = _adapter(worker);
      expect(await adapter.start(), isTrue);

      final result = await adapter.register(_hotkey);

      expect(result.status, HotkeyRegistrationStatus.failed);
      final after = await adapter.register(_hotkey);
      expect(after.status, HotkeyRegistrationStatus.unsupported);
      await adapter.stop();
    }, timeout: limit);
  }
}
