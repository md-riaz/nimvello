# Build your first Flutter app with Nimvello

Run a users list with sample data, show an email under each name, then connect the same screen to your API.

## Run the users list

Install [Flutter and Chrome](https://docs.flutter.dev/platform-integration/web/setup), Git, and the [required Flutter and Dart versions](toolchain.md). In a terminal, run:

```sh
git clone https://github.com/md-riaz/velora-flutter.git
cd velora-flutter/packages/nimvello_cli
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

## Read users from your API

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
flutter run -d chrome --web-port=8080 --dart-define=API_BASE_URL=https://api.example.com
```

Replace `https://api.example.com` with your API base URL. Change a name in the API response and restart the app to see that the screen now uses server data.

The page displays rows. The controller loads them and handles the loading and error states. The module factory chooses the function the controller calls. When a feature grows to include business rules, caching, or several data sources, see where those responsibilities go in the [architecture guide](architecture.md) and how to generate a complete feature in [scaffolding](scaffolding.md).

Adding Nimvello to a Flutter project you already have? Start with [Install & Boot](getting-started.md).
