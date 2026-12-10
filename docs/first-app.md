# Build your first Flutter app with Nimvello

Run a users list with sample data, show an email under each name, then connect the same screen to your API.

## Run the users list

Install [Flutter and Chrome](https://docs.flutter.dev/platform-integration/web/setup), Git, and the [required Flutter and Dart versions](toolchain.md). In a terminal, run:

```sh
git clone https://github.com/md-riaz/nimvello.git
cd nimvello/packages/nimvello_cli
dart pub get
dart run nimvello_cli new ../../users_demo --platforms=web --with-users
cd ../../users_demo
flutter pub get
flutter run -d chrome
```

Chrome opens the **Users** screen with Ada Lovelace and Grace Hopper. The app already starts at `/users`. The names come from sample data inside the app, so you can make your first change without setting up a server.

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

From the generated app directory, scaffold the Sanctum login screen:

```sh
dart run nimvello_cli make:auth --sanctum
```

The command generates the login module, but leaves routing decisions to the app. Add the login route to `lib/app/routes/app_routes.dart`:

```dart
static const login = '/login';
```

In `lib/app/routes/app_router.dart`, import the generated auth files:

```dart
import '../modules/auth/auth_module.dart';
import '../modules/auth/pages/login_page.dart';
```

Then add the login case and require a restored or newly-created session before the existing Users case:

```dart
AppRoutes.login => page(
    settings,
    create: AuthModule.loginController,
    builder: (controller) => LoginPage(controller: controller),
  ),
AppRoutes.users when !Nimvello.auth.check => page(
    settings,
    create: AuthModule.loginController,
    builder: (controller) => LoginPage(controller: controller),
  ),
```

In the generated `login_controller.dart`, change the successful-login destination from `AppRoutes.dashboard` to `AppRoutes.users`.

Finally, in `main.dart`, choose the first route after `Nimvello.boot()` restores any persisted local session:

```dart
final initialRoute = Nimvello.auth.check ? AppRoutes.users : AppRoutes.login;
runApp(UsersDemoApp(initialRoute: initialRoute));
```

Restore is local: boot reads the persisted bearer token and user. It does **not** call the configured `meEndpoint` automatically. Call `await Nimvello.auth.me()` explicitly after boot when startup must refresh the user from the server.

The generated `test/widget_test.dart` boots a guest session. Change its startup assertion to `expect(find.text('Sign in'), findsOneWidget);`, then run `flutter test`.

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

In `UsersModule.controller()`, change `UsersController(loadSampleUsers)` to `UsersController(loadApiUsers)`. Stop Flutter with `q`, then run it again with your base URL:

```sh
flutter run -d chrome --web-port=8080 --dart-define=API_BASE_URL=http://localhost:8000/api
```

Replace the URL with your API base URL. Nimvello automatically sends the stored token as `Authorization: Bearer <token>` for `GET /users`.

Add logout to the `UsersPage` app bar:

```dart
appBar: AppBar(
  title: const Text('Users'),
  actions: [
    IconButton(
      onPressed: () => Nimvello.logout(),
      icon: const Icon(Icons.logout),
      tooltip: 'Log out',
    ),
  ],
),
```

Logout calls the configured endpoint while the token still exists, clears the local session even if that request fails, and redirects to `/login`.

### Laravel JSON contract

The default endpoints are `POST /auth/login`, `POST /auth/logout`, and `GET /auth/me`, relative to `API_BASE_URL`. Override them only when your Laravel routes differ:

```dart
auth: AuthConfig(
  loginEndpoint: '/login',
  logoutEndpoint: '/logout',
  meEndpoint: '/user',
),
```

The generated login sends:

```json
{"email": "admin@example.com", "password": "password"}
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

Seed `admin@example.com` with password `password`, or replace the generated controller defaults with credentials from your own seed. Protect `/users`, `/auth/me`, and `/auth/logout` with `auth:sanctum`; the login route remains public.

For Chrome at `http://localhost:8080`, allow that exact origin in Laravel CORS, including `GET`, `POST`, and `OPTIONS` plus the `Authorization`, `Accept`, and `Content-Type` headers. This walkthrough uses Sanctum bearer tokens, not cookie-based SPA authentication, so it does not require the `/sanctum/csrf-cookie` flow.

The repository verifies these generator shapes and auth contracts with generated-app, mock HTTP, and in-memory storage tests. Its example app uses mock login; no live Laravel server is exercised by those tests, so confirm login, CORS, protected `/users`, restore, and logout against your backend before shipping.

Change a name in the API response and restart the app to see that the authenticated screen now uses server data.

The page displays rows. The controller loads them and handles the loading and error states. The module factory chooses the function the controller calls. When a feature grows to include business rules, caching, or several data sources, see where those responsibilities go in the [architecture guide](architecture.md) and how to generate a complete feature in [scaffolding](scaffolding.md).

Adding Nimvello to a Flutter project you already have? Start with [Install & Boot](getting-started.md).
