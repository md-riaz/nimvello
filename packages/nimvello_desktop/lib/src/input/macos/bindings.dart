import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

/// Lazy-loaded macOS Objective-C, CoreFoundation, CoreGraphics, and
/// ApplicationServices bindings for input automation adapters.
///
/// Nothing in this class opens dynamic libraries until [instance] is accessed
/// on macOS.
class MacosInputBindings {
  MacosInputBindings._() {
    _libobjc = DynamicLibrary.open('/usr/lib/libobjc.A.dylib');
    _coreFoundation = DynamicLibrary.open(
      '/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation',
    );
    _coreGraphics = DynamicLibrary.open(
      '/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics',
    );
    _applicationServices = DynamicLibrary.open(
      '/System/Library/Frameworks/ApplicationServices.framework/ApplicationServices',
    );
    DynamicLibrary.open(
      '/System/Library/Frameworks/Foundation.framework/Foundation',
    );
    DynamicLibrary.open('/System/Library/Frameworks/AppKit.framework/AppKit');

    _objcGetClass = _libobjc
        .lookupFunction<
          Pointer<Void> Function(Pointer<Utf8>),
          Pointer<Void> Function(Pointer<Utf8>)
        >('objc_getClass');
    _selRegisterName = _libobjc
        .lookupFunction<
          Pointer<Void> Function(Pointer<Utf8>),
          Pointer<Void> Function(Pointer<Utf8>)
        >('sel_registerName');
    _objcAutoreleasePoolPush = _libobjc
        .lookupFunction<Pointer<Void> Function(), Pointer<Void> Function()>(
          'objc_autoreleasePoolPush',
        );
    _objcAutoreleasePoolPop = _libobjc
        .lookupFunction<
          Void Function(Pointer<Void>),
          void Function(Pointer<Void>)
        >('objc_autoreleasePoolPop');

    _msgSend0 = _libobjc
        .lookupFunction<
          Pointer<Void> Function(Pointer<Void>, Pointer<Void>),
          Pointer<Void> Function(Pointer<Void>, Pointer<Void>)
        >('objc_msgSend');
    _msgSend1Ptr = _libobjc
        .lookupFunction<
          Pointer<Void> Function(Pointer<Void>, Pointer<Void>, Pointer<Void>),
          Pointer<Void> Function(Pointer<Void>, Pointer<Void>, Pointer<Void>)
        >('objc_msgSend');
    _msgSendPtrAtIndex = _libobjc
        .lookupFunction<
          Pointer<Void> Function(Pointer<Void>, Pointer<Void>, IntPtr),
          Pointer<Void> Function(Pointer<Void>, Pointer<Void>, int)
        >('objc_msgSend');
    _msgSendDataWithBytesLength = _libobjc
        .lookupFunction<
          Pointer<Void> Function(
            Pointer<Void>,
            Pointer<Void>,
            Pointer<Uint8>,
            IntPtr,
          ),
          Pointer<Void> Function(
            Pointer<Void>,
            Pointer<Void>,
            Pointer<Uint8>,
            int,
          )
        >('objc_msgSend');
    _msgSendInt32 = _libobjc
        .lookupFunction<
          Int32 Function(Pointer<Void>, Pointer<Void>),
          int Function(Pointer<Void>, Pointer<Void>)
        >('objc_msgSend');
    _msgSendIntPtr = _libobjc
        .lookupFunction<
          IntPtr Function(Pointer<Void>, Pointer<Void>),
          int Function(Pointer<Void>, Pointer<Void>)
        >('objc_msgSend');
    _msgSendSet2PtrBool = _libobjc
        .lookupFunction<
          Uint8 Function(
            Pointer<Void>,
            Pointer<Void>,
            Pointer<Void>,
            Pointer<Void>,
          ),
          int Function(
            Pointer<Void>,
            Pointer<Void>,
            Pointer<Void>,
            Pointer<Void>,
          )
        >('objc_msgSend');

    _cfRelease = _coreFoundation
        .lookupFunction<
          Void Function(Pointer<Void>),
          void Function(Pointer<Void>)
        >('CFRelease');
    _cfGetTypeID = _coreFoundation
        .lookupFunction<
          IntPtr Function(Pointer<Void>),
          int Function(Pointer<Void>)
        >('CFGetTypeID');
    _cfStringGetTypeID = _coreFoundation
        .lookupFunction<IntPtr Function(), int Function()>('CFStringGetTypeID');
    _cfStringCreateWithCharacters = _coreFoundation
        .lookupFunction<
          Pointer<Void> Function(Pointer<Void>, Pointer<Uint16>, IntPtr),
          Pointer<Void> Function(Pointer<Void>, Pointer<Uint16>, int)
        >('CFStringCreateWithCharacters');
    _cfStringGetLength = _coreFoundation
        .lookupFunction<
          IntPtr Function(Pointer<Void>),
          int Function(Pointer<Void>)
        >('CFStringGetLength');
    _cfStringGetMaximumSizeForEncoding = _coreFoundation
        .lookupFunction<
          IntPtr Function(IntPtr, Uint32),
          int Function(int, int)
        >('CFStringGetMaximumSizeForEncoding');
    _cfStringGetCString = _coreFoundation
        .lookupFunction<
          Uint8 Function(Pointer<Void>, Pointer<Utf8>, IntPtr, Uint32),
          int Function(Pointer<Void>, Pointer<Utf8>, int, int)
        >('CFStringGetCString');

    _cgEventSourceFlagsState = _coreGraphics
        .lookupFunction<Uint64 Function(Int32), int Function(int)>(
          'CGEventSourceFlagsState',
        );
    _cgEventCreateKeyboardEvent = _coreGraphics
        .lookupFunction<
          Pointer<Void> Function(Pointer<Void>, Uint16, Uint8),
          Pointer<Void> Function(Pointer<Void>, int, int)
        >('CGEventCreateKeyboardEvent');
    _cgEventSetFlags = _coreGraphics
        .lookupFunction<
          Void Function(Pointer<Void>, Uint64),
          void Function(Pointer<Void>, int)
        >('CGEventSetFlags');
    _cgEventKeyboardSetUnicodeString = _coreGraphics
        .lookupFunction<
          Void Function(Pointer<Void>, IntPtr, Pointer<Uint16>),
          void Function(Pointer<Void>, int, Pointer<Uint16>)
        >('CGEventKeyboardSetUnicodeString');
    _cgEventPost = _coreGraphics
        .lookupFunction<
          Void Function(Uint32, Pointer<Void>),
          void Function(int, Pointer<Void>)
        >('CGEventPost');

    _axIsProcessTrusted = _applicationServices
        .lookupFunction<Uint8 Function(), int Function()>('AXIsProcessTrusted');
    _axUIElementCreateSystemWide = _applicationServices
        .lookupFunction<Pointer<Void> Function(), Pointer<Void> Function()>(
          'AXUIElementCreateSystemWide',
        );
    _axUIElementCreateApplication = _applicationServices
        .lookupFunction<
          Pointer<Void> Function(Int32),
          Pointer<Void> Function(int)
        >('AXUIElementCreateApplication');
    _axUIElementCopyAttributeValue = _applicationServices
        .lookupFunction<
          Int32 Function(Pointer<Void>, Pointer<Void>, Pointer<Pointer<Void>>),
          int Function(Pointer<Void>, Pointer<Void>, Pointer<Pointer<Void>>)
        >('AXUIElementCopyAttributeValue');
  }

  static MacosInputBindings? _instance;
  static MacosInputBindings get instance =>
      _instance ??= MacosInputBindings._();

  static const int kCFStringEncodingUTF8 = 0x08000100;
  static const int kCGEventSourceStateCombinedSessionState = 0;
  static const int kCGHIDEventTap = 0;
  static const int kCGEventFlagMaskShift = 0x00020000;
  static const int kCGEventFlagMaskControl = 0x00040000;
  static const int kCGEventFlagMaskAlternate = 0x00080000;
  static const int kCGEventFlagMaskCommand = 0x00100000;
  static const int kVKAnsiV = 0x09;

  late final DynamicLibrary _libobjc;
  late final DynamicLibrary _coreFoundation;
  late final DynamicLibrary _coreGraphics;
  late final DynamicLibrary _applicationServices;

  late final Pointer<Void> Function(Pointer<Utf8>) _objcGetClass;
  late final Pointer<Void> Function(Pointer<Utf8>) _selRegisterName;
  late final Pointer<Void> Function() _objcAutoreleasePoolPush;
  late final void Function(Pointer<Void>) _objcAutoreleasePoolPop;

  late final Pointer<Void> Function(Pointer<Void>, Pointer<Void>) _msgSend0;
  late final Pointer<Void> Function(
    Pointer<Void>,
    Pointer<Void>,
    Pointer<Void>,
  )
  _msgSend1Ptr;
  late final Pointer<Void> Function(Pointer<Void>, Pointer<Void>, int)
  _msgSendPtrAtIndex;
  late final Pointer<Void> Function(
    Pointer<Void>,
    Pointer<Void>,
    Pointer<Uint8>,
    int,
  )
  _msgSendDataWithBytesLength;
  late final int Function(Pointer<Void>, Pointer<Void>) _msgSendInt32;
  late final int Function(Pointer<Void>, Pointer<Void>) _msgSendIntPtr;
  late final int Function(
    Pointer<Void>,
    Pointer<Void>,
    Pointer<Void>,
    Pointer<Void>,
  )
  _msgSendSet2PtrBool;

  late final void Function(Pointer<Void>) _cfRelease;
  late final int Function(Pointer<Void>) _cfGetTypeID;
  late final int Function() _cfStringGetTypeID;
  late final Pointer<Void> Function(Pointer<Void>, Pointer<Uint16>, int)
  _cfStringCreateWithCharacters;
  late final int Function(Pointer<Void>) _cfStringGetLength;
  late final int Function(int, int) _cfStringGetMaximumSizeForEncoding;
  late final int Function(Pointer<Void>, Pointer<Utf8>, int, int)
  _cfStringGetCString;

  late final int Function(int) _cgEventSourceFlagsState;
  late final Pointer<Void> Function(Pointer<Void>, int, int)
  _cgEventCreateKeyboardEvent;
  late final void Function(Pointer<Void>, int) _cgEventSetFlags;
  late final void Function(Pointer<Void>, int, Pointer<Uint16>)
  _cgEventKeyboardSetUnicodeString;
  late final void Function(int, Pointer<Void>) _cgEventPost;

  late final int Function() _axIsProcessTrusted;
  late final Pointer<Void> Function() _axUIElementCreateSystemWide;
  late final Pointer<Void> Function(int) _axUIElementCreateApplication;
  late final int Function(Pointer<Void>, Pointer<Void>, Pointer<Pointer<Void>>)
  _axUIElementCopyAttributeValue;

  final Map<String, Pointer<Void>> _classCache = {};
  final Map<String, Pointer<Void>> _selCache = {};

  Pointer<Void> getClass(String name) => _classCache.putIfAbsent(name, () {
    final cStr = name.toNativeUtf8();
    try {
      return _objcGetClass(cStr);
    } finally {
      malloc.free(cStr);
    }
  });

  Pointer<Void> sel(String name) => _selCache.putIfAbsent(name, () {
    final cStr = name.toNativeUtf8();
    try {
      return _selRegisterName(cStr);
    } finally {
      malloc.free(cStr);
    }
  });

  T withAutoreleasePool<T>(T Function() body) {
    final pool = _objcAutoreleasePoolPush();
    try {
      return body();
    } finally {
      _objcAutoreleasePoolPop(pool);
    }
  }

  Pointer<Void> msgSend0(Pointer<Void> target, String selector) {
    if (target == nullptr) return nullptr;
    return _msgSend0(target, sel(selector));
  }

  Pointer<Void> msgSend1Ptr(
    Pointer<Void> target,
    String selector,
    Pointer<Void> arg0,
  ) {
    if (target == nullptr) return nullptr;
    return _msgSend1Ptr(target, sel(selector), arg0);
  }

  Pointer<Void> msgSendPtrAtIndex(
    Pointer<Void> target,
    String selector,
    int index,
  ) {
    if (target == nullptr) return nullptr;
    return _msgSendPtrAtIndex(target, sel(selector), index);
  }

  int msgSendInt32(Pointer<Void> target, String selector) {
    if (target == nullptr) return 0;
    return _msgSendInt32(target, sel(selector));
  }

  int msgSendIntPtr(Pointer<Void> target, String selector) {
    if (target == nullptr) return 0;
    return _msgSendIntPtr(target, sel(selector));
  }

  bool msgSendSet2PtrBool(
    Pointer<Void> target,
    String selector,
    Pointer<Void> arg0,
    Pointer<Void> arg1,
  ) {
    if (target == nullptr) return false;
    return _msgSendSet2PtrBool(target, sel(selector), arg0, arg1) != 0;
  }

  /// Creates an owned `CFStringRef` (toll-free bridged to `NSString*`).
  /// Caller must release it with [cfRelease].
  Pointer<Void> createCfString(String value) {
    final units = value.codeUnits;
    return using((arena) {
      final buf = arena<Uint16>(units.isEmpty ? 1 : units.length);
      for (var i = 0; i < units.length; i++) {
        buf[i] = units[i];
      }
      return _cfStringCreateWithCharacters(nullptr, buf, units.length);
    });
  }

  String? dartStringFromNsString(Pointer<Void> nsString) {
    if (nsString == nullptr) return null;
    final utf8Ptr = msgSend0(nsString, 'UTF8String').cast<Utf8>();
    if (utf8Ptr == nullptr) return null;
    return utf8Ptr.toDartString();
  }

  String? dartStringFromCfString(Pointer<Void> cfValue) {
    if (cfValue == nullptr) return null;
    if (_cfGetTypeID(cfValue) != _cfStringGetTypeID()) return null;
    final len = _cfStringGetLength(cfValue);
    if (len == 0) return '';
    final maxBytes =
        _cfStringGetMaximumSizeForEncoding(len, kCFStringEncodingUTF8) + 1;
    if (maxBytes <= 1) return '';
    final buf = malloc<Uint8>(maxBytes);
    try {
      final ok = _cfStringGetCString(
        cfValue,
        buf.cast<Utf8>(),
        maxBytes,
        kCFStringEncodingUTF8,
      );
      if (ok == 0) return null;
      return buf.cast<Utf8>().toDartString();
    } finally {
      malloc.free(buf);
    }
  }

  Pointer<Void> createNsData(Uint8List bytes) {
    final cls = getClass('NSData');
    if (cls == nullptr) return nullptr;
    return using((arena) {
      final buf = arena<Uint8>(bytes.isEmpty ? 1 : bytes.length);
      if (bytes.isNotEmpty) {
        buf.asTypedList(bytes.length).setAll(0, bytes);
      }
      return _msgSendDataWithBytesLength(
        cls,
        sel('dataWithBytes:length:'),
        buf,
        bytes.length,
      );
    });
  }

  Uint8List? dartBytesFromNsData(Pointer<Void> nsData) {
    if (nsData == nullptr) return null;
    final length = msgSendIntPtr(nsData, 'length');
    if (length <= 0) return Uint8List(0);
    final bytesPtr = msgSend0(nsData, 'bytes').cast<Uint8>();
    if (bytesPtr == nullptr) return null;
    return Uint8List.fromList(bytesPtr.asTypedList(length));
  }

  void cfRelease(Pointer<Void> ref) {
    if (ref != nullptr) _cfRelease(ref);
  }

  bool areModifiersHeld() {
    const mask =
        kCGEventFlagMaskShift |
        kCGEventFlagMaskControl |
        kCGEventFlagMaskAlternate |
        kCGEventFlagMaskCommand;
    final flags = _cgEventSourceFlagsState(
      kCGEventSourceStateCombinedSessionState,
    );
    return (flags & mask) != 0;
  }

  bool postCommandV() {
    final down = _cgEventCreateKeyboardEvent(nullptr, kVKAnsiV, 1);
    if (down == nullptr) return false;
    try {
      _cgEventSetFlags(down, kCGEventFlagMaskCommand);
      _cgEventPost(kCGHIDEventTap, down);
    } finally {
      cfRelease(down);
    }

    final up = _cgEventCreateKeyboardEvent(nullptr, kVKAnsiV, 0);
    if (up == nullptr) return false;
    try {
      _cgEventSetFlags(up, kCGEventFlagMaskCommand);
      _cgEventPost(kCGHIDEventTap, up);
    } finally {
      cfRelease(up);
    }
    return true;
  }

  bool postUnicodeString(String text) {
    if (text.isEmpty) return true;
    final units = text.codeUnits;
    var index = 0;
    const maxChunk = 20;
    while (index < units.length) {
      var end = index + maxChunk;
      if (end > units.length) end = units.length;
      if (end < units.length &&
          end > index &&
          _isHighSurrogate(units[end - 1]) &&
          _isLowSurrogate(units[end])) {
        end--;
      }
      final chunkLen = end - index;
      final ok = using((arena) {
        final buf = arena<Uint16>(chunkLen);
        for (var i = 0; i < chunkLen; i++) {
          buf[i] = units[index + i];
        }
        final down = _cgEventCreateKeyboardEvent(nullptr, 0, 1);
        if (down == nullptr) return false;
        try {
          _cgEventKeyboardSetUnicodeString(down, chunkLen, buf);
          _cgEventPost(kCGHIDEventTap, down);
        } finally {
          cfRelease(down);
        }

        final up = _cgEventCreateKeyboardEvent(nullptr, 0, 0);
        if (up == nullptr) return false;
        try {
          _cgEventKeyboardSetUnicodeString(up, chunkLen, buf);
          _cgEventPost(kCGHIDEventTap, up);
        } finally {
          cfRelease(up);
        }
        return true;
      });
      if (!ok) return false;
      index = end;
    }
    return true;
  }

  static bool _isHighSurrogate(int unit) => unit >= 0xD800 && unit <= 0xDBFF;
  static bool _isLowSurrogate(int unit) => unit >= 0xDC00 && unit <= 0xDFFF;

  bool isAccessibilityTrusted() => _axIsProcessTrusted() != 0;

  Pointer<Void> createSystemWideAxElement() => _axUIElementCreateSystemWide();

  Pointer<Void> createApplicationAxElement(int pid) =>
      _axUIElementCreateApplication(pid);

  Pointer<Void> copyAxAttribute(Pointer<Void> element, String attribute) {
    if (element == nullptr) return nullptr;
    final attrCf = createCfString(attribute);
    if (attrCf == nullptr) return nullptr;
    final out = malloc<Pointer<Void>>();
    out.value = nullptr;
    try {
      final err = _axUIElementCopyAttributeValue(element, attrCf, out);
      if (err != 0) return nullptr;
      return out.value;
    } finally {
      malloc.free(out);
      cfRelease(attrCf);
    }
  }
}
