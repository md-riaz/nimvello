import 'package:flutter/widgets.dart';
import 'package:uuid/uuid.dart';
import 'package:nimvello/nimvello.dart';
import 'package:nimvello_db/nimvello_db.dart';
import 'package:nimvello_offline/nimvello_offline.dart';

import '../../data/conversation.dart';
import '../../data/message.dart';

/// Drives a single conversation's message thread.
///
/// Reads come straight from `nimvello_offline`'s
/// `OfflineFirstRepository.watchQuery` — reactive, local-first, and
/// fully functional offline. [send] writes the new message locally first
/// (so it shows up instantly with `status: 'pending'`) and adds it to the
/// write outbox in the same transaction; [MockChatServerInterceptor] flips it to `'sent'` once
/// the (simulated) server acknowledges it.
class ChatController extends NimvelloController {
  static const _uuid = Uuid();

  final String conversationId;
  final String conversationTitle;
  final OfflineFirstRepository<Message, String> _messages;
  final DbTable<Conversation, String> _conversations;
  final ToggleConnectivitySource toggleSource;

  final messages = <Message>[].obs;
  final composeController = TextEditingController();

  ChatController({
    required this.conversationId,
    required this.conversationTitle,
    required OfflineFirstRepository<Message, String> messagesRepository,
    required DbTable<Conversation, String> conversationsTable,
    required this.toggleSource,
  }) : _messages = messagesRepository,
       _conversations = conversationsTable;

  @override
  void onInit() {
    super.onInit();
    listenStream(
      _messages.watchQuery(
        _messages
            .query()
            .where('conversation_id', conversationId)
            .orderBy('created_at'),
      ),
      messages.assignAll,
    );
  }

  @override
  void onClose() {
    composeController.dispose();
    super.onClose();
  }

  /// Reactive online/offline flag, driven by `nimvello_offline`'s
  /// `ConnectivityService`.
  RxBool get isOnline => NimvelloOffline.connectivity.isOnline;

  Future<void> send(String text) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return;

    final now = DateTime.now();
    final message = Message(
      id: _uuid.v4(),
      conversationId: conversationId,
      body: trimmed,
      outgoing: true,
      status: 'pending',
      createdAt: now,
    );

    // A failed write is reported through Nimvello.feedback by run().
    await run(() async {
      // Local write and outbox row (and an immediate send if already
      // online) — see OfflineFirstRepository.store's dartdoc.
      await _messages.store(message.toMap());

      // Keep the conversations list preview in sync so it doesn't show a
      // stale last message.
      await _conversations.update(conversationId, {
        'last_message': trimmed,
        'last_at': now.millisecondsSinceEpoch,
      });

      // Only clear the compose field once both writes have succeeded, so a
      // thrown error leaves the user's typed text intact instead of losing it.
      composeController.clear();
    }, errorMessage: 'Message could not be sent.');
  }
}
