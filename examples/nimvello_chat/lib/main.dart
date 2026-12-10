import 'material_feedback_presenter.dart';

import 'package:nimvello_flutter_ui/nimvello_flutter_ui.dart';
import 'package:uuid/uuid.dart';
import 'package:nimvello/nimvello.dart';
import 'package:nimvello_db/nimvello_db.dart';
import 'package:nimvello_offline/nimvello_offline.dart';

import 'app/data/chat_schema.dart';
import 'app/data/chat_tables.dart';
import 'app/data/conversation.dart';
import 'app/data/message.dart';
import 'app/offline/mock_chat_server_interceptor.dart';
import 'app/routes/app_pages.dart';
import 'app/routes/app_routes.dart';

const _uuid = Uuid();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final toggleSource = ToggleConnectivitySource();

  await Nimvello.boot(
    feedback: const MaterialFeedbackPresenter(),
    config: const NimvelloConfig(
      appName: 'Nimvello Chat',
      // No real backend — MockChatServerInterceptor (added below) stands in
      // for one, so this URL is never actually dialed.
      apiBaseUrl: 'https://example.invalid',
      notifications: NotificationConfig(
        enabled: false,
        provider: PushProvider.none,
      ),
    ),
    plugins: [
      NimvelloDbPlugin(
        databaseName: 'nimvello_chat.db',
        version: 1,
        migrations: [CreateChatSchema()],
      ),
      NimvelloOfflinePlugin(source: toggleSource),
    ],
  );

  // Registered so the conversations page can reach this exact instance to
  // flip simulated connectivity from its online/offline `Switch`.
  Get.put<ToggleConnectivitySource>(toggleSource, permanent: true);

  // Stands in for a real backend — see its dartdoc for exactly what it does
  // (and does not do).
  Nimvello.api.addInterceptor(MockChatServerInterceptor());

  await _seedDemoDataIfEmpty();

  runApp(const NimvelloChatApp());
}

/// Seeds a couple of conversations with a short back-and-forth so the app
/// isn't empty on first run. Only runs once — skipped on every later launch
/// since `nimvello_chat.db` persists across restarts.
Future<void> _seedDemoDataIfEmpty() async {
  final conversations = conversationsTable();
  final messages = messagesTable();
  if (await conversations.count() > 0) return;

  final now = DateTime.now();

  Future<void> seedConversation({
    required String title,
    required List<(String body, bool outgoing, int minutesAgo)> thread,
  }) async {
    final conversationId = _uuid.v4();
    DateTime? lastAt;
    String? lastMessage;
    for (final (body, outgoing, minutesAgo) in thread) {
      final createdAt = now.subtract(Duration(minutes: minutesAgo));
      await messages.insert(
        Message(
          id: _uuid.v4(),
          conversationId: conversationId,
          body: body,
          outgoing: outgoing,
          status: 'sent',
          createdAt: createdAt,
        ).toMap(),
      );
      lastAt = createdAt;
      lastMessage = body;
    }
    await conversations.insert(
      Conversation(
        id: conversationId,
        title: title,
        lastMessage: lastMessage,
        lastAt: lastAt,
      ).toMap(),
    );
  }

  await seedConversation(
    title: 'Amina',
    thread: [
      ('Hey! Are we still on for lunch tomorrow?', false, 60),
      ('Yes, 1pm works great 👍', true, 58),
      ('Perfect, see you then.', false, 57),
    ],
  );

  await seedConversation(
    title: 'Family Group',
    thread: [
      ("Dad: Don't forget to call grandma this weekend.", false, 200),
      ('On it!', true, 195),
    ],
  );

  await seedConversation(
    title: 'Sam (Work)',
    thread: [('Can you review the PR when you get a chance?', false, 20)],
  );
}

class NimvelloChatApp extends StatelessWidget {
  const NimvelloChatApp({super.key});

  @override
  Widget build(BuildContext context) {
    return GetMaterialApp(
      title: 'Nimvello Chat',
      initialRoute: AppRoutes.conversations,
      getPages: AppPages.routes,
      localizationsDelegates: const [DefaultMaterialLocalizations.delegate],
      builder: (context, child) {
        final brightness = MediaQuery.platformBrightnessOf(context);
        return Theme(
          data: ThemeData(
            useMaterial3: true,
            colorSchemeSeed: const Color(0xFF25D366),
            brightness: brightness,
            extensions: [
              brightness == Brightness.dark
                  ? DesignTokens.dark
                  : DesignTokens.light,
            ],
          ),
          child: ScaffoldMessenger(child: child!),
        );
      },
    );
  }
}
