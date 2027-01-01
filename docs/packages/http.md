# nimvello_http

`nimvello_http` provides a Dio client, typed response decoding, error
normalization, ordered interceptors, multipart uploads, and mock API helpers.
Add it as a Git or path dependency to use it in a Flutter app.

```dart
import 'package:nimvello_http/nimvello_http.dart';

final client = ApiHttpClient(
  baseUrl: 'https://api.example.com',
  session: () => session, // see "Session" below
  responseConfig: const ResponseConfig(dataKey: 'payload'),
);

final response = await client.get<Map<String, dynamic>>(
  '/me',
  parser: (json) => json as Map<String, dynamic>,
);
```

## Contract and fake

`ApiClient` is what `Nimvello.api` returns: `get`, `post`, `put`, `patch`,
`delete`, `upload`, `postWithin`, `cancelUserScope` and `addInterceptor`.
`ApiHttpClient` is the implementation that talks to a server.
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
`StateError`. It reads no file, runs no interceptor, sends no token and asks no
session. `cancelUserScope` fails its user-scoped requests that are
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

## Session

A client without `session` sends no token. `session` answers the
`RequestSession` that is open, or `null`:

```dart
class TokenSession implements RequestSession {
  TokenSession(this.token);

  final String token;

  @override
  bool hasEnded = false;

  @override
  Future<String?> credential() async => hasEnded ? null : token;

  @override
  Future<bool> reject(String credential) async => hasEnded = true;
}

TokenSession? session; // set on sign-in, null after sign-out

final client = ApiHttpClient(
  baseUrl: 'https://api.example.com',
  session: () => session,
  trustedOrigins: [Uri.parse('https://files.example.com')],
);
```

The client asks for the session when a user-scoped request is made, and keeps it
for that request and its retries, so a request never carries the token of a later
session. It reads the `credential()` when it sends and adds an Authorization
header when that is not empty. Only requests to the base URL's origin (same
scheme, host, and port) get it, unless another origin is listed in
`trustedOrigins`. A request whose session `hasEnded` is not sent and fails with
`sessionEnded`. A request sent with `client.dio` takes the session when it
reaches the client's interceptor.

When the server answers a user-scoped request with a 401 that no interceptor
recovers from, the client calls `reject` on that session. The answer becomes
`ApiException.sessionEnded`.

In a Nimvello app, `AuthService` provides the session:
`session: () => Nimvello.auth.requestSession()`. The built-in client does that.
Pass `trustedOrigins` and the [timeouts](#timeouts) to `NimvelloConfig`:

```dart
NimvelloConfig(
  appName: 'My App',
  apiBaseUrl: 'https://api.example.com',
  trustedOrigins: [Uri.parse('https://files.example.com')],
  receiveTimeout: const Duration(minutes: 2),
);
```

On a client that already exists, such as `Nimvello.api`, add to
`client.trustedOrigins`. `cancelUserScope()` cancels outstanding user-scoped
requests and starts a fresh scope for the next session.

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
(one added with `extra[RetryInterceptor.autoKeyExtra]`, as by the offline outbox,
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
umbrella configuration and session, and returns it from `Nimvello.api` as an
`ApiClient`. `Nimvello.boot(api: ...)` replaces it; the replacement brings its
own base URL, token, timeouts and response shape. See the
[API client guide](../api-client.md) for examples.
