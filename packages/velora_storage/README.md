# velora_storage

Storage primitives used by Velora: `VeloraTokenStore` for auth token access,
`VeloraStorageService` for secure token and preferences storage, and
`InMemoryStorage` for volatile use in tests. Initialize the persistent service
with `await VeloraStorageService().init()` before use. Secure token storage
fails closed by default; set `allowInsecureFallback: true` only when plaintext
fallback is acceptable.
