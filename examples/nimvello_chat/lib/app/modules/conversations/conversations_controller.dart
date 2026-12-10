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

  ConversationsController({
    required DbTable<Conversation, String> table,
    required this.toggleSource,
  }) : _table = table;

  @override
  void onInit() {
    super.onInit();
    listenStream(
      _table.watchQuery(_table.query().orderBy('last_at', desc: true)),
      conversations.assignAll,
    );
  }

  /// Reactive online/offline flag, driven by `nimvello_offline`'s
  /// `ConnectivityService` (itself driven by [toggleSource]).
  RxBool get isOnline => NimvelloOffline.connectivity.isOnline;

  /// Reactive outbox: every locally-written message still waiting to reach
  /// the (mock) server shows up here until it's flushed.
  RxList<OfflineRequest> get outboxPending => NimvelloOffline.queue.pending;

  void setOnline(bool online) => toggleSource.setOnline(online);

  void openConversation(Conversation conversation) {
    Nimvello.nav.to(
      AppRoutes.chatPath(conversation.id),
      arguments: conversation,
    );
  }
}
