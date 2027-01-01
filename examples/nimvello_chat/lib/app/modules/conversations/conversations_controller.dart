import 'package:nimvello/nimvello.dart';
import 'package:nimvello_db/nimvello_db.dart';
import 'package:nimvello_offline/nimvello_offline.dart';

import '../../data/conversation.dart';
import '../../routes/app_routes.dart';

/// Drives the conversations list: a reactive read straight from `nimvello_db`
/// (newest activity first), plus the connectivity toggle and outbox badge
/// that make the offline-first story visible in the demo.
class ConversationsController extends NimvelloController {
  final DbTable<Conversation, String> _table;
  final ToggleConnectivitySource toggleSource;

  final conversations = <Conversation>[].obs;

  /// Every locally-written message still waiting to reach the (mock) server.
  final outboxPending = <OutboxEntry>[].obs;

  ConversationsController({required this._table, required this.toggleSource});

  @override
  void onInit() {
    super.onInit();
    listenStream(
      _table.watchQuery(_table.query().orderBy('last_at', desc: true)),
      conversations.assignAll,
    );
    listenStream(
      NimvelloOffline.outbox.watch(state: OutboxState.pending),
      outboxPending.assignAll,
    );
  }

  /// Reactive online/offline flag, driven by `nimvello_offline`'s
  /// `ConnectivityService` (itself driven by [toggleSource]).
  RxBool get isOnline => NimvelloOffline.connectivity.isOnline;

  void setOnline(bool online) => toggleSource.setOnline(online);

  void openConversation(Conversation conversation) {
    Nimvello.nav.to(
      AppRoutes.chatPath(conversation.id),
      arguments: conversation,
    );
  }
}
