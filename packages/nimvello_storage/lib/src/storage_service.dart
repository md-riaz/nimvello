import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
import 'package:shared_preferences_platform_interface/types.dart';

import 'json_object.dart';
import 'secure_storage_exception.dart';
import 'storage.dart';
import 'storage_exception.dart';

/// The [NimvelloStorage] of the device: app data in [SharedPreferences], secure
/// values and the auth token in [FlutterSecureStorage].
///
/// ## Token storage security
///
/// The bearer token is written to the platform secure enclave
/// (Keychain / Keystore). By default the service **never** silently downgrades
/// to unencrypted [SharedPreferences]: if secure storage is unavailable, every
/// operation on it throws a [SecureStorageException], so that a
/// misconfiguration surfaces instead of leaking the token to disk in cleartext.
///
/// On Apple platforms the default Keychain accessibility is
/// [KeychainAccessibility.unlocked_this_device], so secure reads require the
/// device to be unlocked. Jobs that must read tokens while locked after the
/// first unlock following a restart can explicitly configure
/// [KeychainAccessibility.first_unlock_this_device] on both foreground and
/// background [FlutterSecureStorage] instances. Such items remain unavailable
/// before that first unlock; secure-storage failures still fail closed.
///
/// Set [allowInsecureFallback] to `true` only if you knowingly accept plaintext
/// token storage on devices where the secure enclave is unavailable (e.g. some
/// rooted emulators). It is off by default.
class StorageService extends GetxService implements NimvelloStorage {
  static const _defaultTokenKey = 'velora.auth.token';
  static const _fallbackPrefix = '__velora_secure_fallback__.';
  static const _defaultPreferencesPrefix = 'flutter.';

  final String _tokenKey;
  late final SharedPreferences _prefs;
  final FlutterSecureStorage _secureStorage;

  /// Keys whose removal the platform refused: they may still be on disk.
  final _refusedRemovals = <String>{};

  /// When `true`, the token is written to / read from plaintext
  /// [SharedPreferences] if the secure enclave throws. Off by default.
  final bool allowInsecureFallback;

  /// What [SharedPreferences] puts before every key on the platform. An app
  /// that calls `SharedPreferences.setPrefix` passes the same here, so that
  /// [fetchString] finds its keys.
  final String preferencesPrefix;

  StorageService({
    FlutterSecureStorage? secureStorage,
    this._tokenKey = _defaultTokenKey,
    this.allowInsecureFallback = false,
    this.preferencesPrefix = _defaultPreferencesPrefix,
  }) : _secureStorage = secureStorage ?? _defaultSecureStorage;

  /// Hardened platform defaults: keys are AES-GCM encrypted on Android
  /// (the v10 default) and, on Apple platforms, use
  /// [KeychainAccessibility.unlocked_this_device], which requires the device
  /// to be unlocked and prevents migration to another device.
  static const _defaultSecureStorage = FlutterSecureStorage(
    iOptions: IOSOptions(
      accessibility: KeychainAccessibility.unlocked_this_device,
    ),
    mOptions: MacOsOptions(
      accessibility: KeychainAccessibility.unlocked_this_device,
    ),
  );

  /// Creates and initializes storage without booting the Nimvello app facade.
  ///
  /// Use this from a background isolate and pass the same storage options used
  /// by the foreground isolate. Each isolate owns its own service instance.
  static Future<StorageService> initialize({
    FlutterSecureStorage? secureStorage,
    String tokenKey = _defaultTokenKey,
    bool allowInsecureFallback = false,
    String preferencesPrefix = _defaultPreferencesPrefix,
  }) => StorageService(
    secureStorage: secureStorage,
    tokenKey: tokenKey,
    allowInsecureFallback: allowInsecureFallback,
    preferencesPrefix: preferencesPrefix,
  ).init();

  Future<StorageService> init() async {
    _prefs = await _preferences(null, SharedPreferences.getInstance);
    return this;
  }

  /// Refreshes this isolate's preferences cache from [SharedPreferences].
  ///
  /// Await this before reading values written by another isolate. Subsequent
  /// [get] and [getJson] calls read the refreshed snapshot.
  @override
  Future<void> reload() => _preferences(null, _prefs.reload);

  /// Asks the platform, past the cache, which stays as it is. Reloading the
  /// cache instead would take back, for [get], every write of the app that the
  /// platform has not applied yet.
  @override
  Future<String?> fetchString(String key) => _preferences(key, () async {
    final full = '$preferencesPrefix$key';
    final stored = await _platformValues(preferencesPrefix);
    final value = stored[full];
    // A wrong prefix must not pass for a value that was never stored.
    if (value == null &&
        _prefs.containsKey(key) &&
        (await _platformValues('')).keys
            .any((other) => other != full && other.endsWith(key))) {
      throw StateError('Pass StorageService the prefix of SharedPreferences');
    }
    return value as String?;
  });

  Future<Map<String, Object>> _platformValues(String prefix) {
    final platform = SharedPreferencesStorePlatform.instance;
    // getAll() is the default prefix, and every implementation has it.
    return prefix == _defaultPreferencesPrefix
        ? platform.getAll()
        : platform.getAllWithParameters(
            GetAllParameters(filter: PreferencesFilter(prefix: prefix)),
          );
  }

  @override
  Future<void> set(String key, Object value) => switch (value) {
    String() => _change(key, () => _prefs.setString(key, value)),
    int() => _change(key, () => _prefs.setInt(key, value)),
    double() => _change(key, () => _prefs.setDouble(key, value)),
    bool() => _change(key, () => _prefs.setBool(key, value)),
    List<String>() => _change(key, () => _prefs.setStringList(key, value)),
    _ => setJson(key, value),
  };

  @override
  T? get<T>(String key) => _prefs.get(key) as T?;

  @override
  Future<void> remove(String key) => _change(key, () async {
    // The cache drops the key before the platform answers, and on Linux and
    // Windows a reload cannot bring it back, so what was held is noted first.
    final held = _prefs.containsKey(key) || _refusedRemovals.contains(key);
    if (await _prefs.remove(key)) {
      _refusedRemovals.remove(key);
      return true;
    }
    await _prefs.reload();
    // Some platforms answer false for a key that isn't there.
    if (!held && !_prefs.containsKey(key)) return true;
    _refusedRemovals.add(key);
    return false;
  });

  @override
  Future<void> clear() async {
    if (!allowInsecureFallback) return _change(null, _prefs.clear);
    // Secure values that fell back to the preferences stay.
    await reload();
    final secure = {
      for (final flag in _prefs.getKeys())
        if (flag.startsWith(_fallbackPrefix)) ...[
          flag,
          flag.substring(_fallbackPrefix.length),
        ],
    };
    for (final key in _prefs.getKeys().difference(secure)) {
      await remove(key);
    }
  }

  @override
  Future<void> setJson(String key, Object? value) async {
    // A value that isn't JSON is the caller's mistake, not a failed write.
    final json = jsonEncode(value);
    await _change(key, () => _prefs.setString(key, json));
  }

  @override
  Map<String, dynamic>? getJson(String key) =>
      decodeJsonObject(key, _prefs.get(key));

  /// Runs [body] on the preferences, and throws a [StorageException] for
  /// whatever it throws there.
  Future<T> _preferences<T>(String? key, Future<T> Function() body) async {
    try {
      return await body();
    } catch (error, stackTrace) {
      Error.throwWithStackTrace(StorageException(key, error), stackTrace);
    }
  }

  /// A write that the platform answers with `false` failed too.
  Future<void> _change(String? key, Future<bool> Function() body) async {
    if (!await _preferences(key, body)) {
      throw StorageException(key, 'The platform refused the change');
    }
  }

  /// Writes [value] for [key] to the platform secure enclave.
  ///
  /// When [allowInsecureFallback] is `false` (the default), a secure-storage
  /// failure throws a [SecureStorageException] rather than falling back to plaintext
  /// [SharedPreferences]. When `true`, falls back to [SharedPreferences].
  @override
  Future<void> setSecure(String key, String value) async {
    try {
      await _secure(
        SecureStorageOperation.write,
        () => _secureStorage.write(key: key, value: value),
      );
    } on SecureStorageException catch (error, stackTrace) {
      if (!allowInsecureFallback) {
        _warnSecureStorageUnavailable('write', error, stackTrace);
        rethrow;
      }
      await _secure(SecureStorageOperation.write, () async {
        final stored =
            await _prefs.setString(key, value) &&
            await _prefs.setBool('$_fallbackPrefix$key', true);
        if (!stored) throw StateError('The plaintext fallback was not written');
      });
      return;
    }
    // Secure write succeeded — purge any stale plaintext copy from a previous
    // insecure fallback. A cleanup failure must NOT re-trigger the fallback, so
    // it lives outside the write try/catch above.
    try {
      await _prefs.remove(key);
      await _prefs.remove('$_fallbackPrefix$key');
    } catch (_) {
      // Best-effort cleanup; the authoritative value is already in the enclave.
    }
  }

  /// Reads the value for [key] from the platform secure enclave, or `null` if
  /// absent.
  ///
  /// When [allowInsecureFallback] is `false` (the default), any secure-storage
  /// failure throws a [SecureStorageException] after purging any stale
  /// plaintext copy.
  @override
  Future<String?> getSecure(String key) async {
    if (allowInsecureFallback &&
        (_prefs.getBool('$_fallbackPrefix$key') ?? false)) {
      return _prefs.getString(key);
    }
    try {
      final secure = await _secure(
        SecureStorageOperation.read,
        () => _secureStorage.read(key: key),
      );
      if (secure != null) {
        // Purge any stale plaintext copy so old secrets don't linger.
        await _purgePlaintext(key);
        return secure;
      }
    } on SecureStorageException catch (error, stackTrace) {
      if (!allowInsecureFallback) {
        // We refuse to read plaintext — make sure none is left readable.
        await _purgePlaintext(key);
        _warnSecureStorageUnavailable('read', error, stackTrace);
        rethrow;
      }
    }
    if (!allowInsecureFallback) return null;
    // Another isolate can have written it since the cache was filled.
    return _prefs.getString(key) ?? await fetchString(key);
  }

  /// Runs [body] on the platform's secure storage. Whatever it throws there,
  /// an exception of a channel or an error of the browser, is that the storage
  /// could not do it.
  Future<T> _secure<T>(
    SecureStorageOperation operation,
    Future<T> Function() body,
  ) async {
    try {
      return await body();
    } catch (error, stackTrace) {
      Error.throwWithStackTrace(
        SecureStorageException(operation, error),
        stackTrace,
      );
    }
  }

  /// Removes only what is there: reads are frequent, and every remove is a
  /// platform write.
  Future<void> _purgePlaintext(String key) async {
    try {
      for (final entry in [key, '$_fallbackPrefix$key']) {
        if (_prefs.containsKey(entry)) await _prefs.remove(entry);
      }
    } catch (_) {
      // Best effort: it must not hide what the secure storage answered.
    }
  }

  /// Removes [key] from both the platform secure enclave and any plaintext
  /// fallback in [SharedPreferences].
  ///
  /// Throws a [SecureStorageException] if either delete fails, so callers cannot
  /// mistake a partial delete for complete removal.
  @override
  Future<void> removeSecure(String key) async {
    SecureStorageException? secureError;
    StackTrace secureStack = StackTrace.empty;
    try {
      await _secure(
        SecureStorageOperation.delete,
        () => _secureStorage.delete(key: key),
      );
    } on SecureStorageException catch (error, stackTrace) {
      secureError = error;
      secureStack = stackTrace;
    }
    // Always remove the plaintext copy regardless of the secure-delete outcome.
    for (final entry in [key, '$_fallbackPrefix$key']) {
      try {
        await _secure(SecureStorageOperation.delete, () => remove(entry));
      } on SecureStorageException catch (error, stackTrace) {
        if (secureError == null) {
          secureError = error;
          secureStack = stackTrace;
        }
      }
    }
    // Surface a secure-delete failure so logout can't report success while a
    // recoverable secret remains in the keychain/keystore.
    if (secureError != null) {
      _warnSecureStorageUnavailable('delete', secureError, secureStack);
      Error.throwWithStackTrace(secureError, secureStack);
    }
  }

  @override
  Future<void> setToken(String token) => setSecure(_tokenKey, token);

  @override
  Future<String?> getToken() async {
    final token = await getSecure(_tokenKey);
    if (token != null) return token;

    // Migrate a token stored under the legacy default key to the custom key.
    if (_tokenKey == _defaultTokenKey) return null;
    final legacy = await getSecure(_defaultTokenKey);
    if (legacy == null) return null;
    await setToken(legacy);
    await removeSecure(_defaultTokenKey);
    return legacy;
  }

  @override
  Future<void> clearToken() async {
    await removeSecure(_tokenKey);
    if (_tokenKey != _defaultTokenKey) {
      await removeSecure(_defaultTokenKey);
    }
  }

  void _warnSecureStorageUnavailable(
    String op,
    Object error,
    StackTrace stackTrace,
  ) {
    if (!kDebugMode) return;
    debugPrint(
      'StorageService: secure storage $op failed and '
      'allowInsecureFallback is false, so the value was not stored in '
      'plaintext. Error: $error',
    );
  }
}
