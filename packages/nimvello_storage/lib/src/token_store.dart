/// Minimal contract for persisting an authentication token.
///
/// Every method throws a `SecureStorageException` when the store can't be
/// used. `null` from [getToken] means that there is no token, never that it
/// couldn't be read.
abstract interface class TokenStore {
  Future<void> setToken(String token);
  Future<String?> getToken();
  Future<void> clearToken();
}
