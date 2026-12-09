import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:win32/win32.dart' as win32;

import 'clipboard_paste.dart';
import 'foreground_window.dart';
import 'secure_field_guard.dart';
import 'text_injection.dart';

/// Windows Win32 implementation of [ForegroundAppPort].
///
/// Uses `GetForegroundWindow`, `GetWindowThreadProcessId`, `GetWindowText`,
/// `GetClassName`, and `QueryFullProcessImageName` via FFI.
class Win32ForegroundAppAdapter implements ForegroundAppPort {
  const Win32ForegroundAppAdapter();

  @override
  Future<bool> isAppForeground() async {
    if (!Platform.isWindows) return false;
    final hwnd = win32.GetForegroundWindow();
    if (hwnd.isNull) return false;
    return using((arena) {
      final pidPtr = arena<Uint32>();
      win32.GetWindowThreadProcessId(hwnd, pidPtr);
      return pidPtr.value == pid;
    });
  }

  @override
  Future<ForegroundTarget?> captureTarget() async {
    if (!Platform.isWindows) return null;
    final hwnd = win32.GetForegroundWindow();
    if (hwnd.isNull) return null;

    return using((arena) {
      final pidPtr = arena<Uint32>();
      win32.GetWindowThreadProcessId(hwnd, pidPtr);
      final targetPid = pidPtr.value;

      String? windowTitle;
      final titleLen = win32.GetWindowTextLength(hwnd).value;
      if (titleLen > 0) {
        final titleBuf = win32.PWSTR(arena<Uint16>(titleLen + 1).cast<Utf16>());
        final copied = win32.GetWindowText(hwnd, titleBuf, titleLen + 1).value;
        if (copied > 0) {
          windowTitle = titleBuf.toDartString();
        }
      }

      String? windowClass;
      const classBufSize = 256;
      final classBuf = win32.PWSTR(arena<Uint16>(classBufSize).cast<Utf16>());
      final classLen = win32.GetClassName(hwnd, classBuf, classBufSize).value;
      if (classLen > 0) {
        windowClass = classBuf.toDartString();
      }

      final processPath = _queryProcessPath(targetPid, arena);
      final appName = _basename(processPath);

      return ForegroundTarget(
        processId: targetPid == 0 ? null : targetPid,
        windowHandle: hwnd.address,
        appName: appName,
        processPath: processPath,
        windowTitle: windowTitle,
        windowClass: windowClass,
        isCurrentApp: targetPid == pid,
      );
    });
  }

  static String? _queryProcessPath(int targetPid, Arena arena) {
    if (targetPid == 0) return null;
    final handle = win32.OpenProcess(
      win32.PROCESS_QUERY_LIMITED_INFORMATION,
      false,
      targetPid,
    ).value;
    if (handle.isNull) return null;
    try {
      const capacity = 1024;
      final buf = win32.PWSTR(arena<Uint16>(capacity).cast<Utf16>());
      final sizePtr = arena<Uint32>()..value = capacity;
      final ok = win32.QueryFullProcessImageName(
        handle,
        win32.PROCESS_NAME_FORMAT(0),
        buf,
        sizePtr,
      ).value;
      if (!ok || sizePtr.value == 0) return null;
      return buf.toDartString();
    } finally {
      win32.CloseHandle(handle);
    }
  }

  static String? _basename(String? path) {
    if (path == null || path.isEmpty) return null;
    final parts = path.split(RegExp(r'[\\/]'));
    for (var i = parts.length - 1; i >= 0; i--) {
      if (parts[i].isNotEmpty) return parts[i];
    }
    return null;
  }
}

/// Windows Win32 implementation of [ClipboardPastePort] using `OpenClipboard`,
/// `EnumClipboardFormats`, `GetClipboardData`, `SetClipboardData`, and
/// `GetClipboardSequenceNumber`.
class Win32ClipboardPasteAdapter implements ClipboardPastePort {
  const Win32ClipboardPasteAdapter();

  static const _maxOpenAttempts = 5;
  static const _retryDelay = Duration(milliseconds: 10);
  static const _synthesizedTextFormats = {
    1, // CF_TEXT
    7, // CF_OEMTEXT
    16, // CF_LOCALE
  };
  static const _nonHGlobalFormats = {
    2, // CF_BITMAP
    3, // CF_METAFILEPICT
    4, // CF_SYLK
    5, // CF_DIF
    6, // CF_TIFF
    9, // CF_PALETTE
    10, // CF_PENDATA
    11, // CF_RIFF
    12, // CF_WAVE
    14, // CF_ENHMETAFILE
    0x0080, // CF_OWNERDISPLAY
    0x0081, // CF_DSPTEXT
    0x0082, // CF_DSPBITMAP
    0x0083, // CF_DSPMETAFILEPICT
    0x008E, // CF_DSPENHMETAFILE
  };
  static const _oleInternalFormatNames = {
    'DataObject',
    'Ole Private Data',
    'ObjectLink',
    'Link Source',
    'Embed Source',
  };

  @override
  Future<String?> readText() async {
    if (!Platform.isWindows) return null;
    return _withOpenClipboard(_readUnicodeTextUnsafe);
  }

  @override
  Future<int?> writeText(String text) async {
    if (!Platform.isWindows) return null;
    return _withOpenClipboard(() {
      win32.EmptyClipboard();
      if (!_writeUnicodeTextUnsafe(text)) {
        throw StateError('Failed to write Unicode text to Windows clipboard.');
      }
      return win32.GetClipboardSequenceNumber();
    });
  }

  @override
  Future<ClipboardSnapshot> snapshot() async {
    if (!Platform.isWindows) return ClipboardSnapshot();
    return _withOpenClipboard(() {
      final sequence = win32.GetClipboardSequenceNumber();
      final plainText = _readUnicodeTextUnsafe();
      final hasUnicode = plainText != null;
      final entries = <ClipboardEntry>[];

      var format = win32.EnumClipboardFormats(0).value;
      while (format != 0) {
        if (_shouldCaptureFormat(format, hasUnicode: hasUnicode)) {
          final formatName = _readFormatName(format);
          if (formatName == null ||
              !_oleInternalFormatNames.contains(formatName)) {
            final bytes = _readFormatBytesUnsafe(format);
            if (bytes != null) {
              entries.add(
                ClipboardEntry(
                  formatId: format,
                  formatName: formatName,
                  bytes: bytes,
                ),
              );
            }
          }
        }
        format = win32.EnumClipboardFormats(format).value;
      }

      return ClipboardSnapshot(
        plainText: plainText,
        entries: entries,
        sequenceNumber: sequence,
      );
    });
  }

  @override
  Future<bool> restore(
    ClipboardSnapshot snapshot, {
    int? expectedSequenceNumber,
  }) async {
    if (!Platform.isWindows) return false;
    if (expectedSequenceNumber != null &&
        win32.GetClipboardSequenceNumber() != expectedSequenceNumber) {
      return false;
    }

    return _withOpenClipboard(() {
      if (expectedSequenceNumber != null &&
          win32.GetClipboardSequenceNumber() != expectedSequenceNumber) {
        return false;
      }
      win32.EmptyClipboard();
      if (snapshot.isEmpty) return true;

      var restoredAny = false;
      for (final entry in snapshot.entries) {
        final formatId = entry.formatId;
        if (formatId == null) continue;
        if (_writeFormatBytesUnsafe(formatId, entry.bytes)) {
          restoredAny = true;
        }
      }
      if (!restoredAny && snapshot.plainText != null) {
        restoredAny = _writeUnicodeTextUnsafe(snapshot.plainText!);
      }
      return restoredAny;
    });
  }

  Future<T> _withOpenClipboard<T>(T Function() action) async {
    var opened = false;
    for (var attempt = 0; attempt < _maxOpenAttempts; attempt++) {
      opened = win32.OpenClipboard(win32.HWND(nullptr)).value;
      if (opened) break;
      if (attempt + 1 < _maxOpenAttempts) {
        await Future<void>.delayed(_retryDelay);
      }
    }
    if (!opened) {
      throw StateError('Could not open Windows clipboard.');
    }
    try {
      return action();
    } finally {
      win32.CloseClipboard();
    }
  }

  static String? _readUnicodeTextUnsafe() {
    if (!win32.IsClipboardFormatAvailable(win32.CF_UNICODETEXT).value) {
      return null;
    }
    final handle = win32.GetClipboardData(win32.CF_UNICODETEXT).value;
    if (handle.isNull) return null;
    final hGlobal = win32.HGLOBAL(handle);
    final ptr = win32.GlobalLock(hGlobal).value.cast<Utf16>();
    if (ptr == nullptr) return null;
    try {
      return ptr.toDartString();
    } finally {
      win32.GlobalUnlock(hGlobal);
    }
  }

  static bool _writeUnicodeTextUnsafe(String text) {
    final units = text.codeUnits;
    final byteCount = (units.length + 1) * 2;
    final hMem = win32.GlobalAlloc(win32.GMEM_MOVEABLE, byteCount).value;
    if (hMem.isNull) return false;
    final locked = win32.GlobalLock(hMem).value.cast<Uint16>();
    if (locked == nullptr) {
      win32.GlobalFree(hMem);
      return false;
    }
    for (var i = 0; i < units.length; i++) {
      locked[i] = units[i];
    }
    locked[units.length] = 0;
    win32.GlobalUnlock(hMem);

    final result = win32.SetClipboardData(
      win32.CF_UNICODETEXT,
      win32.HANDLE(hMem),
    ).value;
    if (result.isNull) {
      win32.GlobalFree(hMem);
      return false;
    }
    return true;
  }

  static bool _shouldCaptureFormat(int format, {required bool hasUnicode}) {
    if (_nonHGlobalFormats.contains(format)) return false;
    if (format >= 0x0200 && format <= 0x03FF) return false;
    if (hasUnicode && _synthesizedTextFormats.contains(format)) return false;
    return true;
  }

  static String? _readFormatName(int format) {
    if (format < 0xC000) return null;
    return using((arena) {
      const capacity = 256;
      final buf = win32.PWSTR(arena<Uint16>(capacity).cast<Utf16>());
      final len = win32.GetClipboardFormatName(format, buf, capacity).value;
      if (len <= 0) return null;
      return buf.toDartString();
    });
  }

  static Uint8List? _readFormatBytesUnsafe(int format) {
    final handle = win32.GetClipboardData(format).value;
    if (handle.isNull) return null;
    final hGlobal = win32.HGLOBAL(handle);
    final size = win32.GlobalSize(hGlobal).value;
    if (size <= 0) return null;
    final ptr = win32.GlobalLock(hGlobal).value.cast<Uint8>();
    if (ptr == nullptr) return null;
    try {
      return Uint8List.fromList(ptr.asTypedList(size));
    } finally {
      win32.GlobalUnlock(hGlobal);
    }
  }

  static bool _writeFormatBytesUnsafe(int format, Uint8List bytes) {
    final allocSize = bytes.isEmpty ? 1 : bytes.length;
    final hMem = win32.GlobalAlloc(win32.GMEM_MOVEABLE, allocSize).value;
    if (hMem.isNull) return false;
    final locked = win32.GlobalLock(hMem).value.cast<Uint8>();
    if (locked == nullptr) {
      win32.GlobalFree(hMem);
      return false;
    }
    if (bytes.isNotEmpty) {
      locked.asTypedList(bytes.length).setAll(0, bytes);
    } else {
      locked[0] = 0;
    }
    win32.GlobalUnlock(hMem);

    final result = win32.SetClipboardData(format, win32.HANDLE(hMem)).value;
    if (result.isNull) {
      win32.GlobalFree(hMem);
      return false;
    }
    return true;
  }
}

/// Windows Win32 implementation of [TextInjectionPort].
///
/// Uses `GetAsyncKeyState` to wait for held modifier keys to release and
/// `SendInput` for `Ctrl+V` paste and `KEYEVENTF_UNICODE` text typing.
class Win32TextInjectionAdapter implements TextInjectionPort {
  const Win32TextInjectionAdapter();

  static const _modifierVirtualKeys = [
    win32.VK_SHIFT,
    win32.VK_LSHIFT,
    win32.VK_RSHIFT,
    win32.VK_CONTROL,
    win32.VK_LCONTROL,
    win32.VK_RCONTROL,
    win32.VK_MENU,
    win32.VK_LMENU,
    win32.VK_RMENU,
    win32.VK_LWIN,
    win32.VK_RWIN,
  ];

  static const _vkV = win32.VIRTUAL_KEY(0x56);
  static const _unicodeBatchCodeUnits = 128;

  @override
  Future<bool> waitForModifiersRelease({
    Duration timeout = const Duration(seconds: 2),
    Duration pollInterval = const Duration(milliseconds: 15),
  }) async {
    if (!Platform.isWindows) return false;
    final stopwatch = Stopwatch()..start();
    while (_areModifiersHeld()) {
      if (stopwatch.elapsed >= timeout) return false;
      await Future<void>.delayed(pollInterval);
    }
    return true;
  }

  @override
  Future<bool> sendPasteShortcut() async {
    if (!Platform.isWindows) return false;
    return using((arena) {
      final inputs = arena<win32.INPUT>(4);
      _setKeyInput(inputs[0], vk: win32.VK_CONTROL, keyUp: false);
      _setKeyInput(inputs[1], vk: _vkV, keyUp: false);
      _setKeyInput(inputs[2], vk: _vkV, keyUp: true);
      _setKeyInput(inputs[3], vk: win32.VK_CONTROL, keyUp: true);
      final sent = win32.SendInput(4, inputs, sizeOf<win32.INPUT>()).value;
      return sent == 4;
    });
  }

  @override
  Future<bool> typeText(String text) async {
    if (!Platform.isWindows) return false;
    if (text.isEmpty) return true;

    final units = text.codeUnits;
    var offset = 0;
    while (offset < units.length) {
      final end = (offset + _unicodeBatchCodeUnits) > units.length
          ? units.length
          : offset + _unicodeBatchCodeUnits;
      final count = end - offset;
      final eventCount = count * 2;
      final sent = using((arena) {
        final inputs = arena<win32.INPUT>(eventCount);
        for (var i = 0; i < count; i++) {
          final codeUnit = units[offset + i];
          _setUnicodeInput(inputs[i * 2], codeUnit: codeUnit, keyUp: false);
          _setUnicodeInput(inputs[i * 2 + 1], codeUnit: codeUnit, keyUp: true);
        }
        return win32.SendInput(
          eventCount,
          inputs,
          sizeOf<win32.INPUT>(),
        ).value;
      });
      if (sent != eventCount) return false;
      offset = end;
    }
    return true;
  }

  static bool _areModifiersHeld() {
    for (final vk in _modifierVirtualKeys) {
      // High-order bit (0x8000) indicates the key is currently down.
      if ((win32.GetAsyncKeyState(vk) & 0x8000) != 0) {
        return true;
      }
    }
    return false;
  }

  static void _setKeyInput(
    win32.INPUT input, {
    required win32.VIRTUAL_KEY vk,
    required bool keyUp,
  }) {
    input.type = win32.INPUT_KEYBOARD;
    input.ki.wVk = vk;
    input.ki.wScan = 0;
    input.ki.dwFlags = keyUp
        ? win32.KEYEVENTF_KEYUP
        : const win32.KEYBD_EVENT_FLAGS(0);
    input.ki.time = 0;
    input.ki.dwExtraInfo = 0;
  }

  static void _setUnicodeInput(
    win32.INPUT input, {
    required int codeUnit,
    required bool keyUp,
  }) {
    input.type = win32.INPUT_KEYBOARD;
    input.ki.wVk = const win32.VIRTUAL_KEY(0);
    input.ki.wScan = codeUnit;
    input.ki.dwFlags = keyUp
        ? win32.KEYBD_EVENT_FLAGS(
            win32.KEYEVENTF_UNICODE | win32.KEYEVENTF_KEYUP,
          )
        : win32.KEYEVENTF_UNICODE;
    input.ki.time = 0;
    input.ki.dwExtraInfo = 0;
  }
}

/// Windows Win32 & UI Automation implementation of [SecureFieldGuardPort].
///
/// Inspects the focused control via both classic Win32 (`ES_PASSWORD` /
/// `EM_GETPASSWORDCHAR` on `Edit` controls) and Microsoft UI Automation
/// (`IUIAutomation` `UIA_IsPasswordPropertyId`).
class Win32SecureFieldGuardAdapter implements SecureFieldGuardPort {
  const Win32SecureFieldGuardAdapter();

  @override
  Future<SecureFieldCheck> checkFocusedField() async {
    if (!Platform.isWindows) {
      return const SecureFieldCheck(
        status: SecureFieldStatus.unavailable,
        reason: 'Win32 secure field inspection requires Windows.',
      );
    }

    final win32Check = _checkViaWin32Style();
    if (win32Check != null && win32Check.isSecure) {
      return win32Check;
    }

    final uiaCheck = _checkViaUiAutomation();
    if (uiaCheck.isAvailable) {
      return uiaCheck;
    }

    return win32Check ?? uiaCheck;
  }

  static SecureFieldCheck? _checkViaWin32Style() {
    final hwndForeground = win32.GetForegroundWindow();
    if (hwndForeground.isNull) return null;

    return using((arena) {
      final threadId = win32.GetWindowThreadProcessId(hwndForeground, nullptr);
      var targetHwnd = hwndForeground;
      if (threadId != 0) {
        final guiInfo = arena<win32.GUITHREADINFO>();
        guiInfo.ref.cbSize = sizeOf<win32.GUITHREADINFO>();
        if (win32.GetGUIThreadInfo(threadId, guiInfo).value &&
            !guiInfo.ref.hwndFocus.isNull) {
          targetHwnd = guiInfo.ref.hwndFocus;
        }
      }

      String? className;
      const capacity = 256;
      final buf = win32.PWSTR(arena<Uint16>(capacity).cast<Utf16>());
      final len = win32.GetClassName(targetHwnd, buf, capacity).value;
      if (len > 0) className = buf.toDartString();

      final style = win32.GetWindowLongPtr(targetHwnd, win32.GWL_STYLE).value;
      if ((style & win32.ES_PASSWORD) != 0) {
        return SecureFieldCheck(
          status: SecureFieldStatus.secure,
          controlType: className,
        );
      }

      if (className != null && className.toLowerCase().contains('edit')) {
        final resultPtr = arena<IntPtr>();
        final msgOk = win32.SendMessageTimeout(
          targetHwnd,
          win32.EM_GETPASSWORDCHAR,
          const win32.WPARAM(0),
          const win32.LPARAM(0),
          win32.SMTO_ABORTIFHUNG,
          100,
          resultPtr,
        ).value;
        if (msgOk != 0 && resultPtr.value != 0) {
          return SecureFieldCheck(
            status: SecureFieldStatus.secure,
            controlType: className,
          );
        }
      }

      return SecureFieldCheck(
        status: SecureFieldStatus.standard,
        controlType: className,
      );
    });
  }

  static SecureFieldCheck _checkViaUiAutomation() {
    final coInitHr = win32.CoInitializeEx(win32.COINIT_APARTMENTTHREADED);
    final shouldUninitialize =
        coInitHr == win32.S_OK || coInitHr == win32.S_FALSE;
    if (coInitHr.isError && coInitHr != win32.RPC_E_CHANGED_MODE) {
      return SecureFieldCheck(
        status: SecureFieldStatus.unavailable,
        reason: 'COM initialization failed ($coInitHr).',
      );
    }

    final clsid = win32.CUIAutomation.toNative();
    win32.IUIAutomation? automation;
    win32.IUIAutomationElement? focused;

    try {
      automation = win32.CoCreateInstance<win32.IUIAutomation>(
        clsid,
        null,
        win32.CLSCTX_INPROC_SERVER,
      );
      focused = automation.getFocusedElement();
      if (focused == null) {
        return const SecureFieldCheck(
          status: SecureFieldStatus.unavailable,
          reason: 'No focused UI Automation element.',
        );
      }

      final className = _readStringProperty(
        focused,
        win32.UIA_ClassNamePropertyId,
      );
      final isPassword = _readBoolProperty(
        focused,
        win32.UIA_IsPasswordPropertyId,
      );
      if (isPassword == true) {
        return SecureFieldCheck(
          status: SecureFieldStatus.secure,
          controlType: className,
        );
      }
      if (isPassword == false) {
        return SecureFieldCheck(
          status: SecureFieldStatus.standard,
          controlType: className,
        );
      }

      return SecureFieldCheck(
        status: SecureFieldStatus.unavailable,
        controlType: className,
        reason: 'Focused element did not report UIA_IsPassword.',
      );
    } on Object catch (error) {
      return SecureFieldCheck(
        status: SecureFieldStatus.unavailable,
        reason: '$error',
      );
    } finally {
      focused?.release();
      automation?.release();
      win32.free(clsid);
      if (shouldUninitialize) {
        win32.CoUninitialize();
      }
    }
  }

  static bool? _readBoolProperty(
    win32.IUIAutomationElement element,
    win32.UIA_PROPERTY_ID propertyId,
  ) {
    final ptr = element.getCurrentPropertyValue(propertyId);
    try {
      return win32.Variant.fromPointer(ptr).tryGet<bool>();
    } finally {
      win32.VariantClear(ptr);
      win32.free(ptr);
    }
  }

  static String? _readStringProperty(
    win32.IUIAutomationElement element,
    win32.UIA_PROPERTY_ID propertyId,
  ) {
    final ptr = element.getCurrentPropertyValue(propertyId);
    try {
      return win32.Variant.fromPointer(ptr).tryGet<String>();
    } finally {
      win32.VariantClear(ptr);
      win32.free(ptr);
    }
  }
}
