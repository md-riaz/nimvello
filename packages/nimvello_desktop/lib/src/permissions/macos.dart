import 'dart:async';
import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

import 'permissions.dart';

/// Raw `AVAuthorizationStatus` values returned by
/// `AVCaptureDevice.authorizationStatusForMediaType:`.
enum MacOsAvAuthorizationStatus {
  notDetermined,
  restricted,
  denied,
  authorized,
  unknown,
}

/// Low-level macOS OS operations used by [MacOsPermissionAdapter].
abstract interface class MacOsPermissionDriver {
  MacOsAvAuthorizationStatus? checkMicrophoneStatus();

  Future<bool?> requestMicrophoneAccess();

  bool? checkAccessibilityTrusted();

  bool? requestAccessibilityTrustedWithPrompt();

  bool? checkInputMonitoringPreflight();

  bool? requestInputMonitoringAccess();

  Future<bool> openSystemSettingsUrl(String url);
}

/// [OsPermissions] for macOS using `AVCaptureDevice`,
/// `AXIsProcessTrustedWithOptions`, `CGPreflightListenEventAccess` /
/// `CGRequestListenEventAccess`, and System Settings privacy deep-links.
class MacOsPermissionAdapter implements OsPermissions {
  MacOsPermissionAdapter({MacOsPermissionDriver? driver, this._isMacOsOverride})
    : _driver = driver ?? _FfiMacOsPermissionDriver();

  /// System Settings -> Privacy & Security -> Microphone anchor URL.
  static const microphoneSettingsUrl =
      'x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone';

  /// System Settings -> Privacy & Security -> Accessibility anchor URL.
  static const accessibilitySettingsUrl =
      'x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility';

  /// System Settings -> Privacy & Security -> Input Monitoring anchor URL.
  static const inputMonitoringSettingsUrl =
      'x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent';

  final MacOsPermissionDriver _driver;
  final bool? _isMacOsOverride;

  bool get _isMacOs => _isMacOsOverride ?? Platform.isMacOS;

  @override
  Future<OsPermissionStatus> check(OsPermission permission) async {
    if (!_isMacOs) {
      return OsPermissionStatus.unsupported;
    }
    try {
      return switch (permission) {
        OsPermission.microphone => _mapAvStatus(
          _driver.checkMicrophoneStatus(),
        ),
        OsPermission.accessibility => _mapBool(
          _driver.checkAccessibilityTrusted(),
        ),
        OsPermission.inputMonitoring => _mapBool(
          _driver.checkInputMonitoringPreflight(),
        ),
      };
    } on Object catch (error, stackTrace) {
      _fail(permission, error, stackTrace);
    }
  }

  @override
  Future<OsPermissionStatus> request(OsPermission permission) async {
    if (!_isMacOs) {
      return OsPermissionStatus.unsupported;
    }
    try {
      switch (permission) {
        case OsPermission.microphone:
          final granted = await _driver.requestMicrophoneAccess();
          if (granted == null) {
            return OsPermissionStatus.unsupported;
          }
          if (granted) return OsPermissionStatus.granted;
          final current = _mapAvStatus(_driver.checkMicrophoneStatus());
          return current == OsPermissionStatus.unsupported
              ? OsPermissionStatus.denied
              : current;
        case OsPermission.accessibility:
          return _mapBool(_driver.requestAccessibilityTrustedWithPrompt());
        case OsPermission.inputMonitoring:
          return _mapBool(_driver.requestInputMonitoringAccess());
      }
    } on Object catch (error, stackTrace) {
      _fail(permission, error, stackTrace);
    }
  }

  @override
  Future<bool> openSettings(OsPermission permission) async {
    if (!_isMacOs) return false;
    final url = switch (permission) {
      OsPermission.microphone => microphoneSettingsUrl,
      OsPermission.accessibility => accessibilitySettingsUrl,
      OsPermission.inputMonitoring => inputMonitoringSettingsUrl,
    };
    final bool opened;
    try {
      opened = await _driver.openSystemSettingsUrl(url);
    } on Object catch (error, stackTrace) {
      _fail(permission, error, stackTrace);
    }
    if (!opened) throw OsPermissionException(permission);
    return true;
  }

  Never _fail(OsPermission permission, Object error, StackTrace stackTrace) =>
      Error.throwWithStackTrace(
        OsPermissionException(permission, cause: error),
        stackTrace,
      );

  OsPermissionStatus _mapAvStatus(MacOsAvAuthorizationStatus? status) {
    return switch (status) {
      MacOsAvAuthorizationStatus.authorized => OsPermissionStatus.granted,
      MacOsAvAuthorizationStatus.denied => OsPermissionStatus.denied,
      MacOsAvAuthorizationStatus.notDetermined =>
        OsPermissionStatus.notDetermined,
      MacOsAvAuthorizationStatus.restricted => OsPermissionStatus.restricted,
      MacOsAvAuthorizationStatus.unknown ||
      null => OsPermissionStatus.unsupported,
    };
  }

  OsPermissionStatus _mapBool(bool? granted) {
    if (granted == null) return OsPermissionStatus.unsupported;
    return granted ? OsPermissionStatus.granted : OsPermissionStatus.denied;
  }
}

/// Objective-C global block descriptor per the Clang Block ABI specification.
final class _ObjCBlockDescriptor extends Struct {
  @Uint64()
  external int reserved;

  @Uint64()
  external int size;
}

/// Objective-C global block literal (`BLOCK_IS_GLOBAL = 1 << 28`).
final class _ObjCBlockLiteral extends Struct {
  external Pointer<Void> isa;

  @Int32()
  external int flags;

  @Int32()
  external int reserved;

  external Pointer<NativeFunction<Void Function(Pointer<Void>, Uint8)>> invoke;

  external Pointer<_ObjCBlockDescriptor> descriptor;
}

class _FfiMacOsPermissionDriver implements MacOsPermissionDriver {
  static const _objcPath = '/usr/lib/libobjc.A.dylib';
  static const _avFoundationPath =
      '/System/Library/Frameworks/AVFoundation.framework/AVFoundation';
  static const _applicationServicesPath =
      '/System/Library/Frameworks/ApplicationServices.framework/ApplicationServices';
  static const _coreFoundationPath =
      '/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation';
  static const _coreGraphicsPath =
      '/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics';

  static const int _blockIsGlobal = 1 << 28;

  DynamicLibrary? _objc;
  DynamicLibrary? _avFoundation;
  DynamicLibrary? _applicationServices;
  DynamicLibrary? _coreFoundation;
  DynamicLibrary? _coreGraphics;

  DynamicLibrary? _openLib(String path) {
    try {
      return DynamicLibrary.open(path);
    } on Object {
      return null;
    }
  }

  DynamicLibrary? get _libObjc => _objc ??= _openLib(_objcPath);
  DynamicLibrary? get _libAvFoundation =>
      _avFoundation ??= _openLib(_avFoundationPath);
  DynamicLibrary? get _libApplicationServices =>
      _applicationServices ??= _openLib(_applicationServicesPath);
  DynamicLibrary? get _libCoreFoundation =>
      _coreFoundation ??= _openLib(_coreFoundationPath);
  DynamicLibrary? get _libCoreGraphics =>
      _coreGraphics ??= _openLib(_coreGraphicsPath);

  @override
  MacOsAvAuthorizationStatus? checkMicrophoneStatus() {
    final objc = _libObjc;
    final av = _libAvFoundation;
    if (objc == null || av == null) return null;
    if (!av.providesSymbol('AVMediaTypeAudio')) return null;

    final getClass = objc
        .lookupFunction<
          Pointer<Void> Function(Pointer<Utf8>),
          Pointer<Void> Function(Pointer<Utf8>)
        >('objc_getClass');
    final registerSel = objc
        .lookupFunction<
          Pointer<Void> Function(Pointer<Utf8>),
          Pointer<Void> Function(Pointer<Utf8>)
        >('sel_registerName');
    final msgSendStatus = objc
        .lookupFunction<
          IntPtr Function(Pointer<Void>, Pointer<Void>, Pointer<Void>),
          int Function(Pointer<Void>, Pointer<Void>, Pointer<Void>)
        >('objc_msgSend');

    final mediaType = av.lookup<Pointer<Void>>('AVMediaTypeAudio').value;
    if (mediaType == nullptr) return null;

    return using((arena) {
      final cls = getClass('AVCaptureDevice'.toNativeUtf8(allocator: arena));
      if (cls == nullptr) return null;
      final sel = registerSel(
        'authorizationStatusForMediaType:'.toNativeUtf8(allocator: arena),
      );
      final raw = msgSendStatus(cls, sel, mediaType);
      return switch (raw) {
        0 => MacOsAvAuthorizationStatus.notDetermined,
        1 => MacOsAvAuthorizationStatus.restricted,
        2 => MacOsAvAuthorizationStatus.denied,
        3 => MacOsAvAuthorizationStatus.authorized,
        _ => MacOsAvAuthorizationStatus.unknown,
      };
    });
  }

  @override
  Future<bool?> requestMicrophoneAccess() async {
    final objc = _libObjc;
    final av = _libAvFoundation;
    if (objc == null || av == null) return null;
    if (!av.providesSymbol('AVMediaTypeAudio')) return null;

    final process = DynamicLibrary.process();
    if (!process.providesSymbol('_NSConcreteGlobalBlock')) return null;

    final getClass = objc
        .lookupFunction<
          Pointer<Void> Function(Pointer<Utf8>),
          Pointer<Void> Function(Pointer<Utf8>)
        >('objc_getClass');
    final registerSel = objc
        .lookupFunction<
          Pointer<Void> Function(Pointer<Utf8>),
          Pointer<Void> Function(Pointer<Utf8>)
        >('sel_registerName');
    final msgSendRequest = objc
        .lookupFunction<
          Void Function(
            Pointer<Void>,
            Pointer<Void>,
            Pointer<Void>,
            Pointer<Void>,
          ),
          void Function(
            Pointer<Void>,
            Pointer<Void>,
            Pointer<Void>,
            Pointer<Void>,
          )
        >('objc_msgSend');

    final mediaType = av.lookup<Pointer<Void>>('AVMediaTypeAudio').value;
    if (mediaType == nullptr) return null;

    final cls = using(
      (arena) => getClass('AVCaptureDevice'.toNativeUtf8(allocator: arena)),
    );
    if (cls == nullptr) return null;
    final sel = using(
      (arena) => registerSel(
        'requestAccessForMediaType:completionHandler:'.toNativeUtf8(
          allocator: arena,
        ),
      ),
    );

    final completer = Completer<bool>();
    final descriptorPtr = calloc<_ObjCBlockDescriptor>();
    final blockPtr = calloc<_ObjCBlockLiteral>();
    late final NativeCallable<Void Function(Pointer<Void>, Uint8)> callable;

    callable = NativeCallable<Void Function(Pointer<Void>, Uint8)>.listener((
      Pointer<Void> _,
      int granted,
    ) {
      if (!completer.isCompleted) {
        completer.complete(granted != 0);
      }
      callable.close();
      calloc.free(blockPtr);
      calloc.free(descriptorPtr);
    });

    descriptorPtr.ref
      ..reserved = 0
      ..size = sizeOf<_ObjCBlockLiteral>();
    blockPtr.ref
      ..isa = process.lookup<Void>('_NSConcreteGlobalBlock')
      ..flags = _blockIsGlobal
      ..reserved = 0
      ..invoke = callable.nativeFunction
      ..descriptor = descriptorPtr;

    try {
      msgSendRequest(cls, sel, mediaType, blockPtr.cast<Void>());
    } on Object {
      callable.close();
      calloc.free(blockPtr);
      calloc.free(descriptorPtr);
      rethrow;
    }

    return completer.future;
  }

  @override
  bool? checkAccessibilityTrusted() {
    final appServices = _libApplicationServices;
    if (appServices == null) return null;
    if (!appServices.providesSymbol('AXIsProcessTrusted')) return null;

    final isTrusted = appServices
        .lookupFunction<Uint8 Function(), int Function()>('AXIsProcessTrusted');
    return isTrusted() != 0;
  }

  @override
  bool? requestAccessibilityTrustedWithPrompt() {
    final appServices = _libApplicationServices;
    final cf = _libCoreFoundation;
    if (appServices == null || cf == null) return null;
    if (!appServices.providesSymbol('AXIsProcessTrustedWithOptions') ||
        !appServices.providesSymbol('kAXTrustedCheckOptionPrompt') ||
        !cf.providesSymbol('kCFBooleanTrue') ||
        !cf.providesSymbol('CFDictionaryCreate') ||
        !cf.providesSymbol('CFRelease') ||
        !cf.providesSymbol('kCFTypeDictionaryKeyCallBacks') ||
        !cf.providesSymbol('kCFTypeDictionaryValueCallBacks')) {
      return null;
    }

    final promptKey = appServices
        .lookup<Pointer<Void>>('kAXTrustedCheckOptionPrompt')
        .value;
    final cfTrue = cf.lookup<Pointer<Void>>('kCFBooleanTrue').value;
    final keyCallbacks = cf.lookup<Void>('kCFTypeDictionaryKeyCallBacks');
    final valueCallbacks = cf.lookup<Void>('kCFTypeDictionaryValueCallBacks');

    final dictCreate = cf
        .lookupFunction<
          Pointer<Void> Function(
            Pointer<Void>,
            Pointer<Pointer<Void>>,
            Pointer<Pointer<Void>>,
            IntPtr,
            Pointer<Void>,
            Pointer<Void>,
          ),
          Pointer<Void> Function(
            Pointer<Void>,
            Pointer<Pointer<Void>>,
            Pointer<Pointer<Void>>,
            int,
            Pointer<Void>,
            Pointer<Void>,
          )
        >('CFDictionaryCreate');
    final cfRelease = cf
        .lookupFunction<
          Void Function(Pointer<Void>),
          void Function(Pointer<Void>)
        >('CFRelease');
    final isTrustedWithOptions = appServices
        .lookupFunction<
          Uint8 Function(Pointer<Void>),
          int Function(Pointer<Void>)
        >('AXIsProcessTrustedWithOptions');

    return using((arena) {
      final keys = arena<Pointer<Void>>(1)..[0] = promptKey;
      final values = arena<Pointer<Void>>(1)..[0] = cfTrue;
      final dict = dictCreate(
        nullptr,
        keys,
        values,
        1,
        keyCallbacks,
        valueCallbacks,
      );
      if (dict == nullptr) return null;
      try {
        return isTrustedWithOptions(dict) != 0;
      } finally {
        cfRelease(dict);
      }
    });
  }

  @override
  bool? checkInputMonitoringPreflight() {
    final cg = _libCoreGraphics;
    if (cg == null) return null;
    if (!cg.providesSymbol('CGPreflightListenEventAccess')) return null;

    final preflight = cg.lookupFunction<Uint8 Function(), int Function()>(
      'CGPreflightListenEventAccess',
    );
    return preflight() != 0;
  }

  @override
  bool? requestInputMonitoringAccess() {
    final cg = _libCoreGraphics;
    if (cg == null) return null;
    if (!cg.providesSymbol('CGRequestListenEventAccess')) return null;

    final request = cg.lookupFunction<Uint8 Function(), int Function()>(
      'CGRequestListenEventAccess',
    );
    return request() != 0;
  }

  @override
  Future<bool> openSystemSettingsUrl(String url) async {
    final result = await Process.run('/usr/bin/open', [url]);
    return result.exitCode == 0;
  }
}
