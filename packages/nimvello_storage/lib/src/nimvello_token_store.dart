/// Minimal contract for persisting an authentication token.
abstract interface class NimvelloTokenStore {
  Future<void> setToken(String token);
  Future<String?> getToken();
  Future<void> clearToken();
}
