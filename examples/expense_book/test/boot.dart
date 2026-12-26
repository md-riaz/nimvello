import 'package:expense_book/database/schema.dart';
import 'package:nimvello/nimvello.dart';
import 'package:nimvello_db/nimvello_db.dart';
import 'package:nimvello_offline/nimvello_offline.dart';

/// Boots the app's plugins with a database in memory and no connection.
Future<void> bootForTest({FeedbackPresenter? feedback}) => Nimvello.testBoot(
  locales: ['en', 'bn'],
  feedback: feedback,
  plugins: [
    NimvelloDbPlugin.inMemory(appSchema),
    NimvelloOfflinePlugin(source: ToggleConnectivitySource(online: false)),
  ],
);
