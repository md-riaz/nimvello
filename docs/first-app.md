# Build your first Flutter app with Nimvello

Run a users list with sample data, show an email under each name, then connect the same screen to your API.

## Run the users list

Install [Flutter and Chrome](https://docs.flutter.dev/platform-integration/web/setup), Git, and the [required Flutter and Dart versions](toolchain.md). Then install the Nimvello CLI once:

```sh
dart pub global activate --source git https://github.com/md-riaz/nimvello.git --git-path packages/nimvello_cli
```

If Dart warns that its `bin` directory isn't on your `PATH`, add the directory it names. Now create the app and run it:

```sh
nimvello new users_demo --with-users
cd users_demo
flutter run -d chrome
```

Chrome opens the **Users** screen with Ada Lovelace and Grace Hopper. The app already starts at `/users`. The names come from sample data inside the app, so you can make your first change without setting up a server.

To run it as a desktop app instead, create it with `--platforms=windows`, `macos`, or `linux`. See [Build a Nimvello app for desktop](packages/desktop.md#build-a-nimvello-app-for-desktop).

## Add an email under each name

Open `lib/app/modules/users/users_module.dart`. Update the `User` class and the sample list:

```dart
class User {
  const User(this.name, this.email);

  final String name;
  final String email;
}

Future<List<User>> loadSampleUsers() async => const [
  User('Ada Lovelace', 'ada@example.com'),
  User('Grace Hopper', 'grace@example.com'),
];
```

Keep `UsersModule` and the rest of the file. In `UsersPage`, add a subtitle beneath the existing title:

```dart
itemBuilder: (context, index) => ListTile(
  title: Text(users[index].name),
  subtitle: Text(users[index].email),
),
```

Type `R` in the Flutter terminal for a hot restart. Reloading the sample list shows both email addresses.

## Authenticate and read users from your API

From the app directory, add the login:

```sh
nimvello make:auth
```

Restart the app. It now opens on **Sign in**, because the command registered `/login` in `lib/app/routes/app_router.dart` and sends guests there from every route. After signing in, a guest continues to the route they opened first. **Users** and **Dashboard** have a logout button. See [what the command writes](scaffolding.md#scaffold-auth).

Signing in needs the login endpoint of your API, described in the [JSON contract](#json-contract) below. `flutter test` runs without one: the generated tests sign a user in with `Nimvello.actingAs`.

`Nimvello.boot()` restores a session from the stored token and user. It does **not** call the configured `meEndpoint` automatically. Call `await Nimvello.auth.me()` explicitly after boot when startup must refresh the user from the server.

### Connect the protected Users request

Set up an HTTP endpoint at `GET /users` relative to your API base URL. It should return a JSON array like this:

```json
[
  {"name": "Ada Lovelace", "email": "ada@example.com"},
  {"name": "Grace Hopper", "email": "grace@example.com"}
]
```

An object with the array under `data` also works. For Chrome, configure the API to allow requests from `http://localhost:8080`.

Add this function to `users_module.dart`:

```dart
Future<List<User>> loadApiUsers() async {
  final response = await Nimvello.api.get<List<User>>(
    '/users',
    parser: (value) => (value as List<Object?>).map((item) {
      final json = item as Map<String, dynamic>;
      return User(json['name'] as String, json['email'] as String);
    }).toList(),
  );
  final users = response.data;
  if (!response.success || users == null) {
    throw StateError(response.message ?? 'Could not load users');
  }
  return users;
}
```

In `UsersModule.controller()`, change `UsersController(loadSampleUsers)` to `UsersController(loadApiUsers)`. Tests have no API, so end the start test in `test/widget_test.dart` with these lines instead of the ones that look for a sample name:

```dart
await tester.pump();
expect(find.text('Users'), findsWidgets);
```

Stop Flutter with `q`, then run it again with your base URL:

```sh
flutter run -d chrome --web-port=8080 --dart-define=API_BASE_URL=http://localhost:8000/api
```

Replace the URL with your API base URL. Nimvello automatically sends the token of the session as `Authorization: Bearer <token>` for `GET /users`.

When the token expires, the next request ends the session: the app asks the user to sign in again and returns to the same page.

The logout button calls the configured endpoint while the token still exists, clears the local session even if that request fails, and redirects to `/login`.

### JSON contract

The default endpoints are `POST /auth/login`, `POST /auth/logout`, and `GET /auth/me`, relative to `API_BASE_URL`. Override them only when your API's routes differ:

```dart
auth: AuthConfig(
  loginEndpoint: '/login',
  logoutEndpoint: '/logout',
  meEndpoint: '/user',
),
```

The generated login form sends what the user typed:

```json
{"email": "admin@example.com", "password": "password"}
```

If the login fails, answer 422 as Laravel's `ValidationException` does. The form shows each message under its field:

```json
{"message": "These credentials do not match our records.", "errors": {"email": ["These credentials do not match our records."]}}
```

Return either a flat payload or the same payload under `data`:

```json
{
  "token": "1|sanctum-token",
  "user": {
    "id": 1,
    "name": "Admin",
    "email": "admin@example.com",
    "roles": [],
    "permissions": [],
    "features": []
  }
}
```

`access_token` also works instead of `token`. `GET /auth/me` may return the user object directly, under `user`, or under `data`; it is used only when your app explicitly calls `Nimvello.auth.me()`. `POST /auth/logout` may return JSON or an empty successful response.

Seed a user to sign in with. Protect `/users`, `/auth/me`, and `/auth/logout` with `auth:sanctum`; the login route remains public.

For Chrome at `http://localhost:8080`, allow that exact origin in your API's CORS settings, including `GET`, `POST`, and `OPTIONS` plus the `Authorization`, `Accept`, and `Content-Type` headers. This walkthrough uses Sanctum bearer tokens, not cookie-based SPA authentication, so it does not require the `/sanctum/csrf-cookie` flow.

The repository verifies these generator shapes and auth contracts with generated-app, mock HTTP, and in-memory storage tests. Its example app uses mock login; no live Laravel server is exercised by those tests, so confirm login, CORS, protected `/users`, restore, and logout against your backend before shipping.

Change a name in the API response and restart the app to see that the authenticated screen now uses server data.

The page displays rows. The controller loads them and handles the loading and error states. The module factory chooses the function the controller calls. When a feature grows to include business rules, caching, or several data sources, see where those responsibilities go in the [architecture guide](architecture.md) and how to generate a complete feature in [scaffolding](scaffolding.md).

Adding Nimvello to a Flutter project you already have? Start with [Install & Boot](getting-started.md).
