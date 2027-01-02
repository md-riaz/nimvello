import 'package:material_ui/material_ui.dart';
import 'package:nimvello/nimvello.dart';

import 'conversation_model.dart';
import 'conversations_datasource.dart';

/// Manages the conversations list using [NimvelloPaginatedController].
///
/// Swapping [MockConversationsDataSource] with a [RemoteConversationsDataSource]
/// is the only change needed to go from prototype to production.
class HomeController extends NimvelloPaginatedController<ConversationModel> {
  final ConversationsDataSource _dataSource;

  final searchQuery = ''.obs;

  /// Drives infinite scroll from a scroll listener rather than from the list's
  /// build phase, so pagination is never triggered as a build side effect.
  final scrollController = ScrollController();

  static const _loadMoreThreshold = 300.0;

  HomeController({ConversationsDataSource? dataSource})
    : _dataSource = dataSource ?? MockConversationsDataSource();

  @override
  void onInit() {
    super.onInit();
    scrollController.addListener(_onScroll);
  }

  @override
  void onClose() {
    scrollController.removeListener(_onScroll);
    scrollController.dispose();
    super.onClose();
  }

  void _onScroll() {
    if (searchQuery.value.isNotEmpty || !scrollController.hasClients) return;
    final position = scrollController.position;
    if (position.pixels >= position.maxScrollExtent - _loadMoreThreshold) {
      loadMore();
    }
  }

  /// Switches between the light and the dark theme.
  ///
  /// Not a [run]: [failure] is what the list shows, with a Retry that reloads.
  Future<void> toggleTheme() async {
    final next = Nimvello.theme.mode == ThemeMode.dark
        ? ThemeMode.light
        : ThemeMode.dark;
    try {
      await Nimvello.theme.setMode(next);
    } on StorageException catch (error) {
      Nimvello.feedback.error(NimvelloFailure.from(error).message);
    }
  }

  @override
  Future<PaginatedData<ConversationModel>> fetchPage(int page) =>
      _dataSource.getPage(page);

  List<ConversationModel> get filtered {
    final q = searchQuery.value.toLowerCase();
    if (q.isEmpty) return items;
    return items.where((c) => c.title.toLowerCase().contains(q)).toList();
  }

  // NOTE: filters only the in-memory page cache, not all conversations.
  // A conversation starred on a page that hasn't been loaded yet won't
  // appear here until that page is fetched. A production implementation
  // should either load all starred conversations via a dedicated endpoint
  // (e.g. GET /conversations?starred=true) or maintain a separate starred
  // index alongside the paginated list.
  List<ConversationModel> get starred =>
      items.where((c) => c.isStarred).toList();

  void search(String query) => searchQuery.value = query;

  Future<void> startNewChat() async {
    final result = await run(() => _dataSource.create('New conversation'));
    if (result is! Success<ConversationModel>) return;
    final conv = result.value;
    await Nimvello.nav.to('/chat/${conv.id}', arguments: conv);
    await reload();
  }

  Future<void> toggleStar(String id) async {
    if (await run(() => _dataSource.toggleStar(id)) case Failed()) return;
    final idx = items.indexWhere((c) => c.id == id);
    if (idx != -1) {
      items[idx] = items[idx].copyWith(isStarred: !items[idx].isStarred);
    }
  }

  Future<void> renameConversation(String id, String title) async {
    if (await run(() => _dataSource.rename(id, title)) case Failed()) return;
    final idx = items.indexWhere((c) => c.id == id);
    if (idx != -1) {
      items[idx] = items[idx].copyWith(title: title);
    }
  }

  Future<void> deleteConversation(String id) async {
    final confirmed = await Nimvello.feedback.confirm(
      ConfirmationRequest(
        confirmLabel: 'Confirm',
        cancelLabel: 'Cancel',
        title: 'Delete conversation',
        message: 'This will permanently delete the conversation.',
      ),
    );
    if (!confirmed) return;
    if (await run(() => _dataSource.delete(id)) case Failed()) return;
    items.removeWhere((c) => c.id == id);
    Nimvello.feedback.success('Conversation deleted');
  }
}
