/// Minimal contract for persisting an authentication token.
abstract interface class VeloraTokenStore {
  Future<void> setToken(String token);
  Future<String?> getToken();
  Future<void> clearToken();
}
