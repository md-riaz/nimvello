import 'package:drift/native.dart';
import 'package:expense_book/main.dart';
import 'package:nimvello/nimvello.dart';
import 'package:nimvello_db/nimvello_db.dart';
import 'package:nimvello_offline/nimvello_offline.dart';

/// Boots the app's plugins with a database in memory and no connection.
Future<void> bootForTest() => Nimvello.testBoot(
  locales: ['en', 'bn'],
  plugins: [
    NimvelloDbPlugin.fromSchema(appSchema, executor: NativeDatabase.memory()),
    NimvelloOfflinePlugin(source: ToggleConnectivitySource(online: false)),
  ],
);
