import 'package:nimvello_db/nimvello_db.dart';

import 'conversation.dart';
import 'message.dart';

/// Binds a [NimvelloTable] to the `conversations` table. Kept in one place so
/// every caller (boot seeding, the mock server, the conversations module)
/// binds the exact same `fromMap`/`toMap` pair.
NimvelloTable<Conversation, String> conversationsTable() {
  return NimvelloDb.table<Conversation, String>(
    table: 'conversations',
    fromMap: Conversation.fromMap,
    toMap: (conversation) => conversation.toMap(),
  );
}

/// Binds a [NimvelloTable] to the `messages` table. See [conversationsTable].
NimvelloTable<Message, String> messagesTable() {
  return NimvelloDb.table<Message, String>(
    table: 'messages',
    fromMap: Message.fromMap,
    toMap: (message) => message.toMap(),
  );
}
