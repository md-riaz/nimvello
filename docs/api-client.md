# 4 — API Client

**What you'll do:** Call your API through `Nimvello.api`, unwrap `ApiResponse<T>` generics, handle validation errors, and swap in mock data sources for testing.

---

## The `Nimvello.api` facade

`Nimvello.api` is an [`ApiClient`](packages/http.md#contract-and-fake), by default a wrapper around Dio. It applies your configured base URL, injects the session's bearer token into requests to that origin, applies [default timeouts](packages/http.md#timeouts), and turns error responses into `ApiException`.

To use these HTTP primitives independently of `Nimvello.boot()`, construct a
[`ApiHttpClient`](packages/http.md).

Never call Dio directly from a controller or service — always go through a repository.

## Making requests

```dart
// GET with a typed parser
final res = await Nimvello.api.get<List<User>>(
  '/users',
  parser: (json) => (json as List)
      .map((e) => User.fromJson(e as Map<String, dynamic>))
      .toList(),
);
final users = res.data ?? [];

// GET with query parameters
final res = await Nimvello.api.get<List<User>>(
  '/users',
  queryParameters: {'page': 1, 'per_page': 20},
  parser: (json) => (json as List).map((e) => User.fromJson(e)).toList(),
);

// POST
final res = await Nimvello.api.post<User>(
  '/users',
  data: {'name': 'Jane', 'email': 'jane@example.com'},
  parser: (json) => User.fromJson(json as Map<String, dynamic>),
);

// PUT / DELETE
await Nimvello.api.put('/users/$id', data: {'name': 'Updated'});
await Nimvello.api.delete('/users/$id');
```

## `ApiResponse<T>`

Every call returns `ApiResponse<T>`, not the data directly:

```dart
final res = await Nimvello.api.get<User>('/users/1', parser: User.fromJson);

res.data;       // T? — parsed response body
res.message;    // String? — top-level "message" of the response
res.success;    // bool — true for HTTP 2xx
res.statusCode; // int — raw HTTP status code
```

Always check `res.data` for null — a `204 No Content` response has a non-null `ApiResponse` but a null `.data`.

## Error handling

`Nimvello.api` turns an error response into an `ApiException`. `NimvelloController.run()` catches it and returns a `Result`, so a controller needs no `try`/`catch`:

```dart
class UsersController extends NimvelloController {
  Future<void> createUser(String name, String email) async {
    final result = await run(
      () => _dataSource.create(name: name, email: email),
      successMessage: 'User created',
    );
    // A failure was already reported, in the words of its kind.
    if (result case Success(:final value)) users.add(value);
  }
}
```

`ApiException.errors` holds the messages by field, as a `Map<String, List<String>>`. They are read from `errors` in the response, the shape Laravel uses. When your backend uses other keys, name them once in [`NimvelloConfig.response`](#other-response-shapes). In a `NimvelloFormController`, `run()` shows these messages under the form's fields. See [Forms](forms.md).

## REST resources

`ApiRepository` calls the five usual endpoints of a REST resource, so a repository only names the endpoint, the model, and the type of its id:

```dart
class UsersRepository extends ApiRepository<User, int> {
  const UsersRepository() : super('/users', User.fromJson);
}

final users = await const UsersRepository().index();        // GET /users
final user = await const UsersRepository().show(7);         // GET /users/7
```

`store(data)`, `update(id, data)`, and `destroy(id)` send `POST`, `PUT`, and `DELETE`. For UUIDs or slugs write `ApiRepository<User, String>`. The id is encoded into the path, so it stays one segment. A reply to `show`, `store` or `update` that holds no record throws an `ApiException`. Override a method where the API differs, or add one. [`make:module`](scaffolding.md#the-repository) generates this class.

## Other response shapes

By default the payload is in `data`, the message in `message`, and field errors in `errors`. Name the keys of your backend in the config:

```dart
NimvelloConfig(
  appName: 'My App',
  apiBaseUrl: 'https://api.example.com',
  response: const ResponseConfig(dataKey: 'payload', messageKey: 'error'),
)
```

## Testing

```dart
final api = FakeApiClient()..reply('GET', '/users', {'data': []});
await Nimvello.testBoot(api: api);
```

`FakeApiClient` comes from `package:nimvello/testing.dart`; see [the contract and its fake](packages/http.md#contract-and-fake). `ApiRepository` also takes a client in its constructor: `ApiRepository('/users', User.fromJson, api: api)`.

## The data source pattern

When a repository has to choose between sources, put the `Nimvello.api` calls in a data source. Define an abstract interface and choose the implementation in your module factory:

```dart
// Contract — what controllers and services depend on
abstract class UsersDataSource {
  Future<List<User>> list();
  Future<User> create({required String name, required String email});
}

// Production — hits the network
class UsersRemoteDataSource implements UsersDataSource {
  @override
  Future<List<User>> list() async {
    final res = await Nimvello.api.get<List<User>>(
      '/users',
      parser: (json) => (json as List).map((e) => User.fromJson(e)).toList(),
    );
    return res.data ?? [];
  }

  @override
  Future<User> create({required String name, required String email}) async {
    final res = await Nimvello.api.post<User>(
      '/users',
      data: {'name': name, 'email': email},
      parser: (json) => User.fromJson(json as Map<String, dynamic>),
    );
    return res.data!;
  }
}

// Development — returns seeded data with realistic latency
class MockUsersDataSource implements UsersDataSource {
  final _store = <User>[...seeds];

  @override
  Future<List<User>> list() async {
    await MockApi.ok<void>(null, delayMs: 120);
    return List.of(_store);
  }

  @override
  Future<User> create({required String name, required String email}) async {
    final user = User(id: '${_store.length + 1}', name: name, email: email);
    await MockApi.ok(user, delayMs: 80);
    _store.add(user);
    return user;
  }
}
```

Bind `MockUsersDataSource` during development, swap to `UsersRemoteDataSource` for production — your controller is never touched.

---

**Next:** [5 — Permissions →](permissions.md)
