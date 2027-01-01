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

## Contract and fake

`ApiClient` is what `Nimvello.api` returns: `get`, `post`, `put`, `patch`,
`delete`, `upload`, `postWithin`, `cancelUserScope`, `addInterceptor` and
`onUnauthorized`. `ApiHttpClient` is the implementation that talks to a server.
Testable classes take an `ApiClient` in their constructor. What belongs to Dio,
such as `dio`, `trustedOrigins` and `withRequestOptions`, is on
`ApiHttpClient` only.

`FakeApiClient`, from `package:nimvello_http/testing.dart` or
`package:nimvello/testing.dart`, answers without a server:

```dart
final api = FakeApiClient()
  ..reply('GET', '/posts', {'data': []})
  ..reply('POST', '/posts', {'message': 'Invalid'}, statusCode: 422)
  ..fail('DELETE', '/posts/1',
      const ApiException(message: 'Offline', isConnectionError: true));

await Nimvello.testBoot(api: api); // repositories and sign-in use it
expect(api.requests, isEmpty);
```

It decodes an answer as the client does, with its own `responseConfig`, and
records each request in `requests`. A request without an answer throws a
`StateError`. It reads no file, runs no interceptor, sends no token and never
calls `onUnauthorized`. `cancelUserScope` fails its user-scoped requests that are
not answered yet with `sessionEnded`, as the client's. `nimvello_offline` needs an `ApiHttpClient`, so
`testBoot` with it and a fake fails; give the client of a plain `testBoot` a
Dio `HttpClientAdapter` instead.

## Uploads

`upload` sends a file as a multipart POST and reads the answer like `post`: the
`parser` gets the value under `data`, or the whole body without that key.
`ApiResponse.body` is the whole body in both cases.

```dart
final response = await Nimvello.api.upload<int>(
  '/media',
  filePath: path, // or bytes: and filename:
  parser: (json) => (json as Map)['id'] as int,
);
```

## Token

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
not be read (for example, a `parser` threw), `cause` holds the original error. So it
does when the file of an upload can't be read.

A request that ran out of time has `isTimeout` set, next to `isConnectionError`.
`NimvelloFailure.from` turns an `ApiException` into a
[typed failure](core.md#failures-and-results).

A request that you send with a `Dio` of your own fails with a `DioException`,
which says nothing of its failure. `ApiException.fromDio(error)` is the
exception that the client would have thrown.

Apps using the umbrella can keep importing `package:nimvello/nimvello.dart`.
`Nimvello.boot()` registers a `NimvelloApiService` that wires the HTTP client to the
umbrella configuration and token store, and returns it from `Nimvello.api` as an
`ApiClient`. `Nimvello.boot(api: ...)` replaces it; the replacement brings its
own base URL, token, timeouts and response shape. See the
[API client guide](../api-client.md) for examples.
