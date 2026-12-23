# Expense Book

A small, complete app that `nimvello` generated for the most part: login, a list of expenses that works without a connection, and English and Bangla. It talks to a real HTTP API in `server/server.dart`.

## What was generated, what was written

```sh
nimvello new expense_book
nimvello make:auth
nimvello make:module expenses --offline name amount:number spent_on:date
nimvello make:lang bn
```

By hand after that:

- in the form, today as the first value of `spent_on`, and no negative `amount`
- the dashboard with the total and the number of changes that wait
- the Bangla texts in `lang/bn.json`, and some better English ones
- `onRejected` in `lib/main.dart`, which tells the user about a change that the server refused

## Run it

Start the API on your computer. It keeps everything in memory and prints its addresses:

```sh
cd examples/expense_book
flutter pub get
dart server/server.dart
```

In a second terminal, start the app with the address that fits the device:

| Device | `API_BASE_URL` |
|---|---|
| Android emulator | `http://10.0.2.2:8000/api` |
| Phone on the same Wi-Fi | the computer's address that the server printed, for example `http://192.168.0.10:8000/api` |

```sh
flutter run --dart-define=API_BASE_URL=http://192.168.0.10:8000/api
```

Sign in with `ada@example.com` and `password`. If the phone can't reach the server, let port 8000 through the computer's firewall.

To see it work offline, turn on airplane mode, add and edit expenses, and look at the dashboard. Turn it off again: the changes go to the server by themselves.

## Tests

`flutter test` needs neither the server nor a device. `integration_test/app_test.dart` goes through the whole app on an Android emulator, with real airplane mode:

```sh
dart server/server.dart &
dart integration_test/network_switch.dart &
flutter test integration_test --dart-define=API_BASE_URL=http://10.0.2.2:8000/api
```

CI runs it for every change to this app or to a package it uses.

## Other platforms

Only the Android folder is in the repository. `flutter create --platforms=ios,web .` adds others. For web, run `nimvello install nimvello_db` afterwards, which adds the database files.
