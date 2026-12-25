import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart';
import 'package:win32/win32.dart' as win32;

import '../ports.dart';
import '../hotkey/hotkey.dart';

const int _kCmdRegister = 1;
const int _kCmdUnregister = 2;
const int _kCmdUnregisterAll = 3;
const int _kCmdStop = 4;

const int _kReplyReady = 0;
const int _kReplyStartupFailed = 1;
const int _kReplyCommandResult = 2;
const int _kReplySignal = 3;

const int _kModeTrigger = 0;
const int _kModeHold = 1;

const int _kStatusRegistered = 0;
const int _kStatusConflict = 1;
const int _kStatusFailed = 2;
const int _kStatusTimedOut = 3;

const int _kMsgCommand = win32.WM_APP + 101;
const int _kHoldTimerId = 1;
const int _kHoldPollIntervalMs = 30;
const int _kMessageWaitMs = 100;
const int _kMaxWinHotkeyId = 0xBFFF;

base class _HotkeyCommand extends Struct {
  @Int32()
  external int requestId;

  @Int32()
  external int command;

  @Int32()
  external int winHotkeyId;

  @Uint32()
  external int modifiers;

  @Uint32()
  external int vk;

  @Int32()
  external int mode;
}

/// [HotkeyPort] over Win32 `RegisterHotKey` and an on-demand
/// `WH_KEYBOARD_LL` / `GetAsyncKeyState` release tracker for hold (push-to-talk)
/// shortcuts.
///
/// Returns `false` from [start] off-Windows so apps degrade gracefully.
///
/// A command that the worker does not answer within [commandTimeout] fails. If
/// the worker exits or throws, held hotkeys report a release, pending commands
/// fail, and the adapter goes back to not started.
class WindowsHotkeyAdapter implements HotkeyPort {
  WindowsHotkeyAdapter({
    @visibleForTesting bool? isWindowsOverride,
    @visibleForTesting
    void Function(({SendPort sendPort, String className}) args)? workerOverride,
    @visibleForTesting
    ({bool posted, int error}) Function(int hwnd, int command)? postOverride,
    this.commandTimeout = const Duration(seconds: 5),
  }) : _isWindows = isWindowsOverride ?? Platform.isWindows,
       _worker = workerOverride ?? _workerEntryPoint,
       _post = postOverride ?? _postCommand;

  /// How long to wait for the worker to start or to answer a command.
  final Duration commandTimeout;

  final bool _isWindows;
  final void Function(({SendPort sendPort, String className})) _worker;
  final ({bool posted, int error}) Function(int hwnd, int command) _post;
  final Set<String> _heldIds = {};
  final StreamController<HotkeySignal> _signals =
      StreamController<HotkeySignal>.broadcast();

  ReceivePort? _receivePort;
  StreamSubscription<Object?>? _receiveSub;
  Isolate? _workerIsolate;
  int _hwndAddress = 0;
  bool _started = false;
  bool _stopped = false;

  int _nextRequestId = 1;
  int _nextWinHotkeyId = 1;
  final Map<int, Completer<({int status, int error})>> _pendingRequests = {};
  final Map<String, int> _idToWinId = {};
  final Map<int, String> _winIdToId = {};

  @override
  Stream<HotkeySignal> get signals => _signals.stream;

  @override
  Future<bool> start() async {
    if (_stopped) return false;
    if (_started) return true;
    if (!_isWindows) return false;

    final ready = Completer<int>();
    final receivePort = ReceivePort();
    _receivePort = receivePort;

    _receiveSub = receivePort.listen((message) {
      // `onExit` sends null and `onError` sends [error, stack] as strings.
      if (message == null ||
          (message is List<Object?> && message.firstOrNull is String)) {
        if (!ready.isCompleted) {
          ready.completeError(StateError('Hotkey worker stopped.'));
        } else {
          unawaited(_onWorkerLost(receivePort));
        }
        return;
      }
      if (message is! List<Object?> || message.isEmpty) return;
      final kind = message[0]! as int;
      switch (kind) {
        case _kReplyReady:
          if (!ready.isCompleted) {
            ready.complete(message[1]! as int);
          }
        case _kReplyStartupFailed:
          if (!ready.isCompleted) {
            ready.completeError(
              StateError(
                message.length > 1 ? '${message[1]}' : 'Failed to start.',
              ),
            );
          }
        case _kReplyCommandResult:
          final requestId = message[1]! as int;
          final status = message[2]! as int;
          final error = message[3]! as int;
          final completer = _pendingRequests.remove(requestId);
          completer?.complete((status: status, error: error));
        case _kReplySignal:
          final winId = message[1]! as int;
          final signalIndex = message[2]! as int;
          final id = _winIdToId[winId];
          if (id == null || _signals.isClosed) return;
          final signalKind = HotkeySignalKind.values[signalIndex];
          if (signalKind == HotkeySignalKind.pressed) _heldIds.add(id);
          if (signalKind == HotkeySignalKind.released) _heldIds.remove(id);
          _signals.add(HotkeySignal(id: id, kind: signalKind));
      }
    });

    try {
      final className =
          'NimvelloDesktopHotkey_${identityHashCode(this)}_${DateTime.now().microsecondsSinceEpoch}';
      // Awaited below; an early failure must not be reported as unhandled.
      ready.future.ignore();
      _workerIsolate = await Isolate.spawn(
        _worker,
        (sendPort: receivePort.sendPort, className: className),
        onExit: receivePort.sendPort,
        onError: receivePort.sendPort,
        debugName: 'NimvelloDesktopHotkeyWorker',
      );
      _hwndAddress = await ready.future.timeout(commandTimeout);
      _started = true;
      return true;
    } on Object {
      await _cleanupTransport();
      return false;
    }
  }

  @override
  Future<HotkeyRegistrationResult> register(HotkeyDefinition hotkey) async {
    if (!_isWindows || !_started || _stopped) {
      return HotkeyRegistrationResult(
        id: hotkey.id,
        shortcut: hotkey.shortcut,
        status: HotkeyRegistrationStatus.unsupported,
        error: 'Global hotkeys are only supported on Windows.',
      );
    }

    final existingWinId = _idToWinId.remove(hotkey.id);
    if (existingWinId != null) {
      _winIdToId.remove(existingWinId);
      await _sendCommand(command: _kCmdUnregister, winHotkeyId: existingWinId);
    }

    final winId = _allocateWinHotkeyId();
    if (winId == null) {
      return HotkeyRegistrationResult(
        id: hotkey.id,
        shortcut: hotkey.shortcut,
        status: HotkeyRegistrationStatus.failed,
        error: 'No Windows hotkey IDs remain available.',
      );
    }

    final modifiers = _toWindowsModifiers(hotkey.shortcut.modifiers);
    final vk = _toWindowsVirtualKey(hotkey.shortcut.key);
    final mode = hotkey.mode == HotkeyMode.hold ? _kModeHold : _kModeTrigger;

    _idToWinId[hotkey.id] = winId;
    _winIdToId[winId] = hotkey.id;

    final reply = await _sendCommand(
      command: _kCmdRegister,
      winHotkeyId: winId,
      modifiers: modifiers,
      vk: vk,
      mode: mode,
    );

    if (reply.status == _kStatusRegistered) {
      return HotkeyRegistrationResult(
        id: hotkey.id,
        shortcut: hotkey.shortcut,
        status: HotkeyRegistrationStatus.registered,
      );
    }

    _idToWinId.remove(hotkey.id);
    _winIdToId.remove(winId);
    if (reply.status == _kStatusTimedOut) {
      // A late worker may still register it, so take it back.
      unawaited(
        _sendCommand(command: _kCmdUnregister, winHotkeyId: winId),
      );
    }

    if (reply.status == _kStatusConflict) {
      return HotkeyRegistrationResult(
        id: hotkey.id,
        shortcut: hotkey.shortcut,
        status: HotkeyRegistrationStatus.conflict,
        error:
            'Shortcut ${hotkey.shortcut.toAcceleratorString()} is already '
            'registered (Win32 error ${reply.error}).',
      );
    }

    return HotkeyRegistrationResult(
      id: hotkey.id,
      shortcut: hotkey.shortcut,
      status: HotkeyRegistrationStatus.failed,
      error:
          'Failed to register ${hotkey.shortcut.toAcceleratorString()} '
          '(Win32 error ${reply.error}).',
    );
  }

  @override
  Future<void> unregister(String id) async {
    if (!_started || _stopped) return;
    final winId = _idToWinId.remove(id);
    if (winId == null) return;
    _winIdToId.remove(winId);
    await _sendCommand(command: _kCmdUnregister, winHotkeyId: winId);
  }

  @override
  Future<void> unregisterAll() async {
    if (!_started || _stopped) return;
    _idToWinId.clear();
    _winIdToId.clear();
    await _sendCommand(command: _kCmdUnregisterAll);
  }

  @override
  Future<void> stop() async {
    if (_stopped) return;
    _stopped = true;
    if (_started) {
      _idToWinId.clear();
      _winIdToId.clear();
      try {
        await _sendCommand(command: _kCmdStop);
      } on Object {
        // Proceed with local teardown even if the worker already exited.
      }
      _started = false;
    }
    await _cleanupTransport();
    if (!_signals.isClosed) {
      await _signals.close();
    }
  }

  Future<void> _onWorkerLost(ReceivePort port) async {
    // A message from a worker that was already torn down.
    if (!identical(port, _receivePort) || _stopped) return;
    _started = false;
    for (final id in _heldIds) {
      _signals.add(HotkeySignal(id: id, kind: HotkeySignalKind.released));
    }
    _idToWinId.clear();
    _winIdToId.clear();
    await _cleanupTransport();
  }

  Future<void> _cleanupTransport() async {
    _heldIds.clear();
    _hwndAddress = 0;
    for (final completer in _pendingRequests.values) {
      if (!completer.isCompleted) {
        completer.complete((status: _kStatusFailed, error: 0));
      }
    }
    _pendingRequests.clear();
    await _receiveSub?.cancel();
    _receiveSub = null;
    _receivePort?.close();
    _receivePort = null;
    _workerIsolate?.kill(priority: Isolate.beforeNextEvent);
    _workerIsolate = null;
  }

  int? _allocateWinHotkeyId() {
    for (var attempt = 0; attempt < _kMaxWinHotkeyId; attempt++) {
      final candidate = _nextWinHotkeyId;
      _nextWinHotkeyId = _nextWinHotkeyId >= _kMaxWinHotkeyId
          ? 1
          : _nextWinHotkeyId + 1;
      if (!_winIdToId.containsKey(candidate)) return candidate;
    }
    return null;
  }

  Future<({int status, int error})> _sendCommand({
    required int command,
    int winHotkeyId = 0,
    int modifiers = 0,
    int vk = 0,
    int mode = 0,
  }) {
    if (_hwndAddress == 0) {
      return Future.value((status: _kStatusFailed, error: 0));
    }
    final requestId = _nextRequestId++;
    final completer = Completer<({int status, int error})>();
    _pendingRequests[requestId] = completer;

    final cmdPtr = calloc<_HotkeyCommand>();
    cmdPtr.ref
      ..requestId = requestId
      ..command = command
      ..winHotkeyId = winHotkeyId
      ..modifiers = modifiers
      ..vk = vk
      ..mode = mode;

    final result = _post(_hwndAddress, cmdPtr.address);
    if (!result.posted) {
      calloc.free(cmdPtr);
      _pendingRequests.remove(requestId);
      completer.complete((status: _kStatusFailed, error: result.error));
    }
    // The command memory belongs to the worker once posted, so a timeout does
    // not free it.
    return completer.future.timeout(
      commandTimeout,
      onTimeout: () {
        _pendingRequests.remove(requestId);
        return (status: _kStatusTimedOut, error: 0);
      },
    );
  }

  static ({bool posted, int error}) _postCommand(int hwnd, int command) {
    final posted = win32.PostMessage(
      win32.HWND(Pointer.fromAddress(hwnd)),
      _kMsgCommand,
      win32.WPARAM(0),
      win32.LPARAM(command),
    );
    return (posted: posted.value, error: posted.error);
  }
}

final class _WorkerHotkeyEntry {
  _WorkerHotkeyEntry({
    required this.winHotkeyId,
    required this.modifiers,
    required this.vk,
    required this.mode,
  });

  final int winHotkeyId;
  final int modifiers;
  final int vk;
  final int mode;

  bool get hasControl => (modifiers & win32.MOD_CONTROL) != 0;
  bool get hasAlt => (modifiers & win32.MOD_ALT) != 0;
  bool get hasShift => (modifiers & win32.MOD_SHIFT) != 0;
  bool get hasMeta => (modifiers & win32.MOD_WIN) != 0;
}

void _workerEntryPoint(({SendPort sendPort, String className}) args) {
  final sendPort = args.sendPort;
  final className = args.className;

  final entries = <int, _WorkerHotkeyEntry>{};
  final heldEntries = <int, _WorkerHotkeyEntry>{};
  var hwnd = win32.HWND(nullptr);
  var hookHandle = win32.HHOOK(nullptr);
  var timerActive = false;
  var running = true;

  final hInstance = win32.HINSTANCE(win32.GetModuleHandle(null).value);
  late final NativeCallable<win32.HOOKPROC> hookCallable;

  void stopHoldTrackingIfIdle() {
    if (heldEntries.isNotEmpty) return;
    if (hookHandle.isNotNull) {
      win32.UnhookWindowsHookEx(hookHandle);
      hookHandle = win32.HHOOK(nullptr);
    }
    if (timerActive && hwnd.isNotNull) {
      win32.KillTimer(hwnd, _kHoldTimerId);
      timerActive = false;
    }
  }

  void releaseHeldEntry(int winHotkeyId) {
    final removed = heldEntries.remove(winHotkeyId);
    if (removed == null) return;
    sendPort.send(<Object?>[
      _kReplySignal,
      winHotkeyId,
      HotkeySignalKind.released.index,
    ]);
    stopHoldTrackingIfIdle();
  }

  void releaseAllHeld() {
    for (final winId in List<int>.of(heldEntries.keys)) {
      releaseHeldEntry(winId);
    }
  }

  void ensureHoldTracking() {
    if (heldEntries.isEmpty) return;
    if (hookHandle.isNull) {
      final res = win32.SetWindowsHookEx(
        win32.WH_KEYBOARD_LL,
        hookCallable.nativeFunction,
        hInstance,
        0,
      );
      if (res.value.isNotNull) {
        hookHandle = res.value;
      }
    }
    if (!timerActive && hwnd.isNotNull) {
      final timerId = win32.SetTimer(
        hwnd,
        _kHoldTimerId,
        _kHoldPollIntervalMs,
        null,
      );
      timerActive = timerId.value != 0;
    }
  }

  int hookProc(int nCode, int wParam, int lParam) {
    if (nCode >= 0 &&
        heldEntries.isNotEmpty &&
        (wParam == win32.WM_KEYUP || wParam == win32.WM_SYSKEYUP)) {
      final kb = Pointer<win32.KBDLLHOOKSTRUCT>.fromAddress(lParam).ref;
      final releasedVk = kb.vkCode;
      for (final entry in List<_WorkerHotkeyEntry>.of(heldEntries.values)) {
        if (_isReleaseForEntry(releasedVk, entry)) {
          releaseHeldEntry(entry.winHotkeyId);
        }
      }
    }
    return win32.CallNextHookEx(
      hookHandle,
      nCode,
      win32.WPARAM(wParam),
      win32.LPARAM(lParam),
    );
  }

  hookCallable = NativeCallable<win32.HOOKPROC>.isolateLocal(
    hookProc,
    exceptionalReturn: 0,
  );

  int wndProc(Pointer hWndPtr, int msg, int wParam, int lParam) {
    switch (msg) {
      case win32.WM_HOTKEY:
        final entry = entries[wParam];
        if (entry == null) return 0;
        if (entry.mode == _kModeTrigger) {
          sendPort.send(<Object?>[
            _kReplySignal,
            wParam,
            HotkeySignalKind.triggered.index,
          ]);
        } else {
          if (!heldEntries.containsKey(wParam)) {
            heldEntries[wParam] = entry;
            sendPort.send(<Object?>[
              _kReplySignal,
              wParam,
              HotkeySignalKind.pressed.index,
            ]);
            ensureHoldTracking();
          }
        }
        return 0;

      case win32.WM_TIMER:
        if (wParam == _kHoldTimerId && heldEntries.isNotEmpty) {
          for (final entry in List<_WorkerHotkeyEntry>.of(heldEntries.values)) {
            if (!_isEntryStillPressed(entry)) {
              releaseHeldEntry(entry.winHotkeyId);
            }
          }
        }
        return 0;

      case _kMsgCommand:
        final cmdPtr = Pointer<_HotkeyCommand>.fromAddress(lParam);
        final requestId = cmdPtr.ref.requestId;
        final command = cmdPtr.ref.command;
        final winHotkeyId = cmdPtr.ref.winHotkeyId;
        final modifiers = cmdPtr.ref.modifiers;
        final vk = cmdPtr.ref.vk;
        final mode = cmdPtr.ref.mode;
        calloc.free(cmdPtr);

        switch (command) {
          case _kCmdRegister:
            final res = win32.RegisterHotKey(
              hwnd,
              winHotkeyId,
              win32.HOT_KEY_MODIFIERS(modifiers | win32.MOD_NOREPEAT),
              vk,
            );
            if (res.value) {
              entries[winHotkeyId] = _WorkerHotkeyEntry(
                winHotkeyId: winHotkeyId,
                modifiers: modifiers,
                vk: vk,
                mode: mode,
              );
              sendPort.send(<Object?>[
                _kReplyCommandResult,
                requestId,
                _kStatusRegistered,
                0,
              ]);
            } else {
              final status = res.error == win32.ERROR_HOTKEY_ALREADY_REGISTERED
                  ? _kStatusConflict
                  : _kStatusFailed;
              sendPort.send(<Object?>[
                _kReplyCommandResult,
                requestId,
                status,
                res.error,
              ]);
            }

          case _kCmdUnregister:
            releaseHeldEntry(winHotkeyId);
            if (entries.remove(winHotkeyId) != null) {
              win32.UnregisterHotKey(hwnd, winHotkeyId);
            }
            sendPort.send(<Object?>[
              _kReplyCommandResult,
              requestId,
              _kStatusRegistered,
              0,
            ]);

          case _kCmdUnregisterAll:
            releaseAllHeld();
            for (final winId in List<int>.of(entries.keys)) {
              win32.UnregisterHotKey(hwnd, winId);
            }
            entries.clear();
            sendPort.send(<Object?>[
              _kReplyCommandResult,
              requestId,
              _kStatusRegistered,
              0,
            ]);

          case _kCmdStop:
            releaseAllHeld();
            for (final winId in List<int>.of(entries.keys)) {
              win32.UnregisterHotKey(hwnd, winId);
            }
            entries.clear();
            stopHoldTrackingIfIdle();
            sendPort.send(<Object?>[
              _kReplyCommandResult,
              requestId,
              _kStatusRegistered,
              0,
            ]);
            win32.DestroyWindow(hwnd);
        }
        return 0;

      case win32.WM_DESTROY:
        running = false;
        win32.PostQuitMessage(0);
        return 0;

      default:
        return win32.DefWindowProc(
          win32.HWND(hWndPtr),
          msg,
          win32.WPARAM(wParam),
          win32.LPARAM(lParam),
        );
    }
  }

  final wndProcCallable = NativeCallable<win32.WNDPROC>.isolateLocal(
    wndProc,
    exceptionalReturn: 0,
  );

  var registeredClass = false;
  using((arena) {
    final classNamePtr = className.toNativeUtf16(allocator: arena);
    final windowNamePtr = ''.toNativeUtf16(allocator: arena);

    final wc = arena<win32.WNDCLASSEX>();
    wc.ref.cbSize = sizeOf<win32.WNDCLASSEX>();
    wc.ref.lpfnWndProc = wndProcCallable.nativeFunction;
    wc.ref.hInstance = hInstance;
    wc.ref.lpszClassName = win32.PWSTR(classNamePtr);

    final atom = win32.RegisterClassEx(wc);
    if (atom.value == 0) {
      sendPort.send(<Object?>[
        _kReplyStartupFailed,
        'RegisterClassEx failed (${atom.error})',
      ]);
      return;
    }
    registeredClass = true;

    final created = win32.CreateWindowEx(
      win32.WINDOW_EX_STYLE(0),
      win32.PCWSTR(classNamePtr),
      win32.PCWSTR(windowNamePtr),
      win32.WINDOW_STYLE(0),
      0,
      0,
      0,
      0,
      win32.HWND_MESSAGE,
      null,
      hInstance,
      null,
    );
    if (created.value.isNull) {
      sendPort.send(<Object?>[
        _kReplyStartupFailed,
        'CreateWindowEx failed (${created.error})',
      ]);
      return;
    }
    hwnd = created.value;
    sendPort.send(<Object?>[_kReplyReady, hwnd.address]);
  });

  if (hwnd.isNotNull) {
    final msgPtr = calloc<win32.MSG>();
    // Not GetMessage: an isolate blocked in native code cannot be stopped, so
    // the engine would wait for it forever and the app would never exit. The
    // window can close without [HotkeyPort.stop], so the wait has a limit.
    // It stays synchronous, because the window belongs to this thread.
    while (running) {
      win32.MsgWaitForMultipleObjectsEx(
        0,
        null,
        _kMessageWaitMs,
        win32.QS_ALLINPUT,
        win32.MWMO_INPUTAVAILABLE,
      );
      while (running &&
          win32.PeekMessage(msgPtr, null, 0, 0, win32.PM_REMOVE)) {
        if (msgPtr.ref.message == win32.WM_QUIT) {
          running = false;
        } else {
          win32.TranslateMessage(msgPtr);
          win32.DispatchMessage(msgPtr);
        }
      }
    }
    calloc.free(msgPtr);
  }

  stopHoldTrackingIfIdle();
  hookCallable.close();
  wndProcCallable.close();
  if (registeredClass) {
    using((arena) {
      final classNamePtr = className.toNativeUtf16(allocator: arena);
      win32.UnregisterClass(win32.PCWSTR(classNamePtr), hInstance);
    });
  }
}

bool _isKeyDown(int vk) => (win32.GetAsyncKeyState(vk) & 0x8000) != 0;

bool _isEntryStillPressed(_WorkerHotkeyEntry entry) {
  if (!_isKeyDown(entry.vk)) return false;
  if (entry.hasControl && !_isKeyDown(win32.VK_CONTROL)) return false;
  if (entry.hasAlt && !_isKeyDown(win32.VK_MENU)) return false;
  if (entry.hasShift && !_isKeyDown(win32.VK_SHIFT)) return false;
  if (entry.hasMeta &&
      !_isKeyDown(win32.VK_LWIN) &&
      !_isKeyDown(win32.VK_RWIN)) {
    return false;
  }
  return true;
}

bool _isReleaseForEntry(int releasedVk, _WorkerHotkeyEntry entry) {
  if (releasedVk == entry.vk) return true;
  if (entry.hasControl) {
    if (releasedVk == win32.VK_CONTROL) return true;
    if (releasedVk == win32.VK_LCONTROL && !_isKeyDown(win32.VK_RCONTROL)) {
      return true;
    }
    if (releasedVk == win32.VK_RCONTROL && !_isKeyDown(win32.VK_LCONTROL)) {
      return true;
    }
  }
  if (entry.hasAlt) {
    if (releasedVk == win32.VK_MENU) return true;
    if (releasedVk == win32.VK_LMENU && !_isKeyDown(win32.VK_RMENU)) {
      return true;
    }
    if (releasedVk == win32.VK_RMENU && !_isKeyDown(win32.VK_LMENU)) {
      return true;
    }
  }
  if (entry.hasShift) {
    if (releasedVk == win32.VK_SHIFT) return true;
    if (releasedVk == win32.VK_LSHIFT && !_isKeyDown(win32.VK_RSHIFT)) {
      return true;
    }
    if (releasedVk == win32.VK_RSHIFT && !_isKeyDown(win32.VK_LSHIFT)) {
      return true;
    }
  }
  if (entry.hasMeta) {
    if (releasedVk == win32.VK_LWIN && !_isKeyDown(win32.VK_RWIN)) {
      return true;
    }
    if (releasedVk == win32.VK_RWIN && !_isKeyDown(win32.VK_LWIN)) {
      return true;
    }
  }
  return false;
}

int _toWindowsModifiers(Set<HotkeyModifier> modifiers) {
  var flags = 0;
  for (final modifier in modifiers) {
    flags |= switch (modifier) {
      HotkeyModifier.control => win32.MOD_CONTROL,
      HotkeyModifier.alt => win32.MOD_ALT,
      HotkeyModifier.shift => win32.MOD_SHIFT,
      HotkeyModifier.meta => win32.MOD_WIN,
    };
  }
  return flags;
}

int _toWindowsVirtualKey(HotkeyKey key) {
  return switch (key) {
    HotkeyKey.a => win32.VK_A,
    HotkeyKey.b => win32.VK_B,
    HotkeyKey.c => win32.VK_C,
    HotkeyKey.d => win32.VK_D,
    HotkeyKey.e => win32.VK_E,
    HotkeyKey.f => win32.VK_F,
    HotkeyKey.g => win32.VK_G,
    HotkeyKey.h => win32.VK_H,
    HotkeyKey.i => win32.VK_I,
    HotkeyKey.j => win32.VK_J,
    HotkeyKey.k => win32.VK_K,
    HotkeyKey.l => win32.VK_L,
    HotkeyKey.m => win32.VK_M,
    HotkeyKey.n => win32.VK_N,
    HotkeyKey.o => win32.VK_O,
    HotkeyKey.p => win32.VK_P,
    HotkeyKey.q => win32.VK_Q,
    HotkeyKey.r => win32.VK_R,
    HotkeyKey.s => win32.VK_S,
    HotkeyKey.t => win32.VK_T,
    HotkeyKey.u => win32.VK_U,
    HotkeyKey.v => win32.VK_V,
    HotkeyKey.w => win32.VK_W,
    HotkeyKey.x => win32.VK_X,
    HotkeyKey.y => win32.VK_Y,
    HotkeyKey.z => win32.VK_Z,
    HotkeyKey.digit0 => win32.VK_0,
    HotkeyKey.digit1 => win32.VK_1,
    HotkeyKey.digit2 => win32.VK_2,
    HotkeyKey.digit3 => win32.VK_3,
    HotkeyKey.digit4 => win32.VK_4,
    HotkeyKey.digit5 => win32.VK_5,
    HotkeyKey.digit6 => win32.VK_6,
    HotkeyKey.digit7 => win32.VK_7,
    HotkeyKey.digit8 => win32.VK_8,
    HotkeyKey.digit9 => win32.VK_9,
    HotkeyKey.f1 => win32.VK_F1,
    HotkeyKey.f2 => win32.VK_F2,
    HotkeyKey.f3 => win32.VK_F3,
    HotkeyKey.f4 => win32.VK_F4,
    HotkeyKey.f5 => win32.VK_F5,
    HotkeyKey.f6 => win32.VK_F6,
    HotkeyKey.f7 => win32.VK_F7,
    HotkeyKey.f8 => win32.VK_F8,
    HotkeyKey.f9 => win32.VK_F9,
    HotkeyKey.f10 => win32.VK_F10,
    HotkeyKey.f11 => win32.VK_F11,
    HotkeyKey.f12 => win32.VK_F12,
    HotkeyKey.f13 => win32.VK_F13,
    HotkeyKey.f14 => win32.VK_F14,
    HotkeyKey.f15 => win32.VK_F15,
    HotkeyKey.f16 => win32.VK_F16,
    HotkeyKey.f17 => win32.VK_F17,
    HotkeyKey.f18 => win32.VK_F18,
    HotkeyKey.f19 => win32.VK_F19,
    HotkeyKey.f20 => win32.VK_F20,
    HotkeyKey.f21 => win32.VK_F21,
    HotkeyKey.f22 => win32.VK_F22,
    HotkeyKey.f23 => win32.VK_F23,
    HotkeyKey.f24 => win32.VK_F24,
    HotkeyKey.space => win32.VK_SPACE,
    HotkeyKey.enter => win32.VK_RETURN,
    HotkeyKey.escape => win32.VK_ESCAPE,
    HotkeyKey.tab => win32.VK_TAB,
    HotkeyKey.backspace => win32.VK_BACK,
    HotkeyKey.delete => win32.VK_DELETE,
    HotkeyKey.insert => win32.VK_INSERT,
    HotkeyKey.home => win32.VK_HOME,
    HotkeyKey.end => win32.VK_END,
    HotkeyKey.pageUp => win32.VK_PRIOR,
    HotkeyKey.pageDown => win32.VK_NEXT,
    HotkeyKey.arrowUp => win32.VK_UP,
    HotkeyKey.arrowDown => win32.VK_DOWN,
    HotkeyKey.arrowLeft => win32.VK_LEFT,
    HotkeyKey.arrowRight => win32.VK_RIGHT,
    HotkeyKey.pause => win32.VK_PAUSE,
    HotkeyKey.printScreen => win32.VK_SNAPSHOT,
    HotkeyKey.capsLock => win32.VK_CAPITAL,
    HotkeyKey.numLock => win32.VK_NUMLOCK,
    HotkeyKey.scrollLock => win32.VK_SCROLL,
    HotkeyKey.minus => win32.VK_OEM_MINUS,
    HotkeyKey.equal => win32.VK_OEM_PLUS,
    HotkeyKey.bracketLeft => win32.VK_OEM_4,
    HotkeyKey.bracketRight => win32.VK_OEM_6,
    HotkeyKey.backslash => win32.VK_OEM_5,
    HotkeyKey.semicolon => win32.VK_OEM_1,
    HotkeyKey.quote => win32.VK_OEM_7,
    HotkeyKey.backquote => win32.VK_OEM_3,
    HotkeyKey.comma => win32.VK_OEM_COMMA,
    HotkeyKey.period => win32.VK_OEM_PERIOD,
    HotkeyKey.slash => win32.VK_OEM_2,
    HotkeyKey.numpad0 => win32.VK_NUMPAD0,
    HotkeyKey.numpad1 => win32.VK_NUMPAD1,
    HotkeyKey.numpad2 => win32.VK_NUMPAD2,
    HotkeyKey.numpad3 => win32.VK_NUMPAD3,
    HotkeyKey.numpad4 => win32.VK_NUMPAD4,
    HotkeyKey.numpad5 => win32.VK_NUMPAD5,
    HotkeyKey.numpad6 => win32.VK_NUMPAD6,
    HotkeyKey.numpad7 => win32.VK_NUMPAD7,
    HotkeyKey.numpad8 => win32.VK_NUMPAD8,
    HotkeyKey.numpad9 => win32.VK_NUMPAD9,
    HotkeyKey.numpadAdd => win32.VK_ADD,
    HotkeyKey.numpadSubtract => win32.VK_SUBTRACT,
    HotkeyKey.numpadMultiply => win32.VK_MULTIPLY,
    HotkeyKey.numpadDivide => win32.VK_DIVIDE,
    HotkeyKey.numpadDecimal => win32.VK_DECIMAL,
  };
}
