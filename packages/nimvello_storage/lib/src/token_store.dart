/// Minimal contract for persisting an authentication token.
///
/// Every method throws a `SecureStorageException` when the store can't be
/// used. `null` from [getToken] means that there is no token, never that it
/// couldn't be read. A [setToken] that throws can have deleted the token before
/// it: the Keychain plugin does when it can't update an item.
abstract interface class TokenStore {
  Future<void> setToken(String token);
  Future<String?> getToken();
  Future<void> clearToken();
}
