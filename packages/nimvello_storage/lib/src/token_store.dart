/// Minimal contract for persisting an authentication token.
abstract interface class TokenStore {
  Future<void> setToken(String token);
  Future<String?> getToken();
  Future<void> clearToken();
}

typedef NimvelloTokenStore = TokenStore;
