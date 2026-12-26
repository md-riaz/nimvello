import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'secure_storage_exception.dart';
import 'token_store.dart';

/// Persists app data ([SharedPreferences]) and the auth token
/// ([FlutterSecureStorage]).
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
class StorageService extends GetxService implements TokenStore {
  static const _defaultTokenKey = 'velora.auth.token';
  static const _fallbackPrefix = '__velora_secure_fallback__.';

  final String _tokenKey;
  late final SharedPreferences _prefs;
  final FlutterSecureStorage _secureStorage;

  /// When `true`, the token is written to / read from plaintext
  /// [SharedPreferences] if the secure enclave throws. Off by default.
  final bool allowInsecureFallback;

  StorageService({
    FlutterSecureStorage? secureStorage,
    this._tokenKey = _defaultTokenKey,
    this.allowInsecureFallback = false,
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
  }) => StorageService(
    secureStorage: secureStorage,
    tokenKey: tokenKey,
    allowInsecureFallback: allowInsecureFallback,
  ).init();

  Future<StorageService> init() async {
    _prefs = await SharedPreferences.getInstance();
    return this;
  }

  /// Refreshes this isolate's preferences cache from [SharedPreferences].
  ///
  /// Await this before reading values written by another isolate. Subsequent
  /// [get] and [getJson] calls read the refreshed snapshot.
  Future<void> reload() => _prefs.reload();

  Future<void> set(String key, Object value) async {
    switch (value) {
      case String():
        await _prefs.setString(key, value);
      case int():
        await _prefs.setInt(key, value);
      case double():
        await _prefs.setDouble(key, value);
      case bool():
        await _prefs.setBool(key, value);
      case List<String>():
        await _prefs.setStringList(key, value);
      default:
        await setJson(key, value);
    }
  }

  T? get<T>(String key) => _prefs.get(key) as T?;

  Future<void> remove(String key) => _prefs.remove(key);

  Future<void> clear() => _prefs.clear();

  Future<void> setJson(String key, Object? value) {
    return _prefs.setString(key, jsonEncode(value));
  }

  Map<String, dynamic>? getJson(String key) {
    final value = _prefs.getString(key);
    if (value == null) return null;
    try {
      final decoded = jsonDecode(value);
      return decoded is Map<String, dynamic> ? decoded : null;
    } on FormatException {
      return null;
    }
  }

  /// Writes [value] for [key] to the platform secure enclave.
  ///
  /// When [allowInsecureFallback] is `false` (the default), a secure-storage
  /// failure throws a [SecureStorageException] rather than falling back to plaintext
  /// [SharedPreferences]. When `true`, falls back to [SharedPreferences].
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
      await _prefs.setString(key, value);
      await _prefs.setBool('$_fallbackPrefix$key', true);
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
    return allowInsecureFallback ? _prefs.getString(key) : null;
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
    for (final entry in [key, '$_fallbackPrefix$key']) {
      if (_prefs.containsKey(entry)) await _prefs.remove(entry);
    }
  }

  /// Removes [key] from both the platform secure enclave and any plaintext
  /// fallback in [SharedPreferences].
  ///
  /// Throws a [SecureStorageException] if the secure-storage delete fails, so callers cannot mistake a
  /// partial delete for complete removal.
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
    await _prefs.remove(key);
    await _prefs.remove('$_fallbackPrefix$key');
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
