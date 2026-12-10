import 'package:nimvello/nimvello.dart';

import 'conversation_model.dart';

abstract class ConversationsDataSource {
  Future<PaginatedData<ConversationModel>> getPage(int page);
  Future<ConversationModel?> getById(String id);
  Future<ConversationModel> create(String title);
  Future<void> delete(String id);
  Future<void> rename(String id, String title);
  Future<void> toggleStar(String id);
  Future<void> clearHistory(String id);

  /// Updates the conversation's list preview (last message + timestamp) so the
  /// conversations list stays consistent after a new message is sent.
  Future<void> updateLastMessage(
    String id,
    String lastMessage, {
    DateTime? updatedAt,
  });
}

/// In-memory mock that simulates the real `/api/conversations` REST endpoints
/// via [MockApi].  Swap this with a [RemoteConversationsDataSource] that
/// calls [Nimvello.api] to go live without changing anything upstream.
///
/// The store is static so [HomeController] and [ChatController] share state
/// within a session without a real backend.
class MockConversationsDataSource implements ConversationsDataSource {
  static final List<ConversationModel> _store = _seed();

  @override
  Future<PaginatedData<ConversationModel>> getPage(int page) async {
    final raw = await MockApi.paginated(
      _store.map((c) => c.toJson()).toList(),
      page: page,
      perPage: 5,
      total: _store.length,
    );
    return PaginatedData.fromJson(
      raw,
      (v) => ConversationModel.fromJson(v as Map<String, dynamic>),
    );
  }

  @override
  Future<ConversationModel?> getById(String id) async {
    await MockApi.ok<void>(null, delayMs: 50);
    try {
      return _store.firstWhere((c) => c.id == id);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<ConversationModel> create(String title) async {
    final created = ConversationModel(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      title: title,
      lastMessage: '',
      updatedAt: DateTime.now(),
    );
    _store.insert(0, created);
    return MockApi.ok<ConversationModel>(
      created.toJson(),
      parser: (v) => ConversationModel.fromJson(v as Map<String, dynamic>),
    );
  }

  @override
  Future<void> delete(String id) async {
    await MockApi.ok<void>(null, delayMs: 200);
    _store.removeWhere((c) => c.id == id);
  }

  @override
  Future<void> rename(String id, String title) async {
    await MockApi.ok<void>(null, delayMs: 150);
    final idx = _store.indexWhere((c) => c.id == id);
    if (idx != -1) _store[idx] = _store[idx].copyWith(title: title);
  }

  @override
  Future<void> toggleStar(String id) async {
    await MockApi.ok<void>(null, delayMs: 100);
    final idx = _store.indexWhere((c) => c.id == id);
    if (idx != -1) {
      _store[idx] = _store[idx].copyWith(isStarred: !_store[idx].isStarred);
    }
  }

  @override
  Future<void> clearHistory(String id) async {
    await MockApi.ok<void>(null, delayMs: 100);
    final idx = _store.indexWhere((c) => c.id == id);
    if (idx != -1) {
      _store[idx] = _store[idx].copyWith(
        lastMessage: '',
        updatedAt: DateTime.now(),
      );
    }
  }

  @override
  Future<void> updateLastMessage(
    String id,
    String lastMessage, {
    DateTime? updatedAt,
  }) async {
    await MockApi.ok<void>(null, delayMs: 50);
    final idx = _store.indexWhere((c) => c.id == id);
    if (idx != -1) {
      _store[idx] = _store[idx].copyWith(
        lastMessage: lastMessage,
        updatedAt: updatedAt ?? DateTime.now(),
      );
    }
  }

  static List<ConversationModel> _seed() {
    final now = DateTime.now();
    return [
      ConversationModel(
        id: '1',
        title: 'Explaining quantum entanglement',
        lastMessage:
            'Think of it like two coins that always land on opposite sides…',
        updatedAt: now.subtract(const Duration(minutes: 4)),
        isStarred: true,
      ),
      ConversationModel(
        id: '2',
        title: 'Python script for CSV batch processing',
        lastMessage: 'Here\'s the updated version with async support…',
        updatedAt: now.subtract(const Duration(hours: 2)),
      ),
      ConversationModel(
        id: '3',
        title: 'React hooks best practices',
        lastMessage: 'useEffect cleanup functions are often overlooked…',
        updatedAt: now.subtract(const Duration(hours: 5)),
        isStarred: true,
      ),
      ConversationModel(
        id: '4',
        title: 'Planning a 2-week trip to Japan',
        lastMessage:
            'For cherry blossom season, March–April in Tokyo is perfect…',
        updatedAt: now.subtract(const Duration(days: 1)),
      ),
      ConversationModel(
        id: '5',
        title: 'Debugging TypeScript generics',
        lastMessage: 'Conditional types don\'t distribute over union types the way you\'d expect…',
        updatedAt: now.subtract(const Duration(days: 1, hours: 3)),
      ),
      ConversationModel(
        id: '6',
        title: 'Writing a senior engineer cover letter',
        lastMessage: 'I\'ve revised the opening paragraph to lead with impact…',
        updatedAt: now.subtract(const Duration(days: 2)),
      ),
      ConversationModel(
        id: '7',
        title: 'SQL query optimisation — slow JOIN',
        lastMessage: 'A composite index on (user_id, created_at) should cut that from 4s to under 50ms…',
        updatedAt: now.subtract(const Duration(days: 3)),
      ),
      ConversationModel(
        id: '8',
        title: 'Explain monads to a JavaScript dev',
        lastMessage: 'You\'ve been using monads already — Promise is one!…',
        updatedAt: now.subtract(const Duration(days: 5)),
      ),
    ];
  }
}
