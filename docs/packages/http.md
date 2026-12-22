# nimvello_http

`nimvello_http` provides a Dio client, typed response decoding, error
normalization, ordered interceptors, multipart uploads, and mock API helpers.
Add it as a Git or path dependency to use it in a Flutter app.

```dart
import 'package:nimvello_http/nimvello_http.dart';

final client = ApiHttpClient(
  baseUrl: 'https://api.example.com',
  readToken: tokenStore.getToken,
  responseConfig: const ResponseConfig(dataKey: 'payload'),
);

final response = await client.get<Map<String, dynamic>>(
  '/me',
  parser: (json) => json as Map<String, dynamic>,
);
```

`readToken` is optional. The client reads it for each request and adds an
Authorization header when it returns a non-empty token. Your app decides where
tokens are stored. `cancelUserScope()` cancels outstanding user-scoped requests
and starts a fresh scope for the next session. Set `onUnauthorized` to learn when
the server rejects the token of a user-scoped request. `AuthService` uses it to
end the session.

Apps using the umbrella can keep importing `package:nimvello/nimvello.dart`.
`Nimvello.boot()` registers a `NimvelloApiService` that wires the HTTP client to the
umbrella configuration and token store. Existing calls through `Nimvello.api`
and the API service constructor keep their signatures. See the
[API client guide](../api-client.md) for examples.
