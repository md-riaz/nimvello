# velora_http

`velora_http` provides a Dio client, typed response decoding, error
normalization, ordered interceptors, multipart uploads, and mock API helpers.
Add it as a Git or path dependency to use it in a Flutter app.

```dart
import 'package:velora_http/velora_http.dart';

final client = VeloraHttpClient(
  baseUrl: 'https://api.example.com',
  readToken: tokenStore.getToken,
  responseConfig: const VeloraResponseConfig(dataKey: 'payload'),
);

final response = await client.get<Map<String, dynamic>>(
  '/me',
  parser: (json) => json as Map<String, dynamic>,
);
```

`readToken` is optional. The client reads it for each request and adds an
Authorization header when it returns a non-empty token. Your app decides where
tokens are stored. `cancelUserScope()` cancels outstanding user-scoped requests
and starts a fresh scope for the next session.

Apps using the umbrella can keep importing `package:velora/velora.dart`.
`Velora.boot()` registers a `VeloraApiService` that wires the HTTP client to the
umbrella configuration and token store. Existing calls through `Velora.api`
and the API service constructor keep their signatures. See the
[API client guide](../api-client.md) for examples.
