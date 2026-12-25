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

`readToken` is optional. The client reads it for each request to the base URL's
origin (same scheme, host, and port) and adds an Authorization header when it
returns a non-empty token. Requests to any other origin get no token unless that
origin is listed:

```dart
final client = ApiHttpClient(
  baseUrl: 'https://api.example.com',
  readToken: tokenStore.getToken,
  trustedOrigins: [Uri.parse('https://files.example.com')],
);
```

In a Nimvello app, pass `trustedOrigins` and the [timeouts](#timeouts) to `NimvelloConfig`:

```dart
NimvelloConfig(
  appName: 'My App',
  apiBaseUrl: 'https://api.example.com',
  trustedOrigins: [Uri.parse('https://files.example.com')],
  receiveTimeout: const Duration(minutes: 2),
);
```

On a client that already exists, such as `Nimvello.api`, add to
`client.trustedOrigins`. Your app decides where
tokens are stored. `cancelUserScope()` cancels outstanding user-scoped requests
and starts a fresh scope for the next session. Set `onUnauthorized` to learn when
the server rejects the token of a user-scoped request. `AuthService` uses it to
end the session.

## Timeouts

| Constructor argument | Default | Meaning |
|---|---|---|
| `connectTimeout` | 15 seconds | Opening the connection |
| `receiveTimeout` | 30 seconds | Waiting for the response, then between chunks of it |
| `sendTimeout` | 30 seconds | Sending a request body |

Pass `null` to turn one off. With `Nimvello.api`, set
`connectTimeout`, `receiveTimeout` and `sendTimeout` on `NimvelloConfig`. Options on a single
request win.

Transfers are not held to the inherited limits where those would cut them off.
An upload (`FormData`, stream, or byte body) has no send or receive timeout. On
the web, a browser counts the connect and receive timeouts over the whole
request, so uploads and byte or stream downloads there have neither, and no
request has a send timeout. A `ResponseType.stream` request, such as for
server-sent events, has no inherited receive timeout, so it can stay silent. A
long poll that stays silent for longer than `receiveTimeout` needs its own
`Options(receiveTimeout: ...)`.

## Retries

`RetryInterceptor` retries connection errors and timeouts for GET, HEAD,
OPTIONS, and TRACE. A write may have reached the server before it failed, so it
is retried only when it carries an `Idempotency-Key` header that you set
(one added with `extra[RetryInterceptor.autoKeyExtra]`, as by the offline queue,
doesn't count), has
`extra[RetryInterceptor.retryKey] == true`, or the interceptor was built with
`retryNonIdempotent: true`. `FormData` is cloned for each attempt, and a raw
stream body is never retried.

## Errors

Failures are `ApiException`s. When the server answered but the response could
not be read (for example, a `parser` threw), `cause` holds the original error.

Apps using the umbrella can keep importing `package:nimvello/nimvello.dart`.
`Nimvello.boot()` registers a `NimvelloApiService` that wires the HTTP client to the
umbrella configuration and token store. Existing calls through `Nimvello.api`
and the API service constructor keep their signatures. See the
[API client guide](../api-client.md) for examples.
