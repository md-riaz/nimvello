import 'package:get/get.dart';

import '../support/paginated_data.dart';
import '../validation/controller.dart';

/// Result type for cursor/keyset-based pagination.
///
/// [C] is the cursor type — typically [String] (opaque token) or [int] (ID).
///
/// ```dart
/// CursorPage<UserModel, String>(
///   data: users,
///   nextCursor: response.meta['next_cursor'],
/// )
/// ```
class CursorPage<T, C> {
  final List<T> data;

  /// Cursor for the next page. `null` when there are no more pages.
  final C? nextCursor;

  const CursorPage({required this.data, this.nextCursor});

  bool get hasMore => nextCursor != null;
}

/// One page load at a time, and a reload replaces the one that runs.
mixin _PageLoading on NimvelloController {
  final isRefreshing = false.obs;

  /// Counts the reloads, so that a page asked for before one is dropped.
  int _generation = 0;

  /// Apart from [loading], which every [run] of the controller sets.
  bool _fetching = false;

  Future<void> _reload(void Function() reset) async {
    final generation = ++_generation;
    isRefreshing.value = true;
    reset();
    await _loadPage();
    if (generation == _generation) isRefreshing.value = false;
  }

  Future<void> _loadPage();

  Future<void> _fetch<R>(
    Future<R> Function() request,
    void Function(R result) apply,
  ) async {
    final generation = _generation;
    _fetching = true;
    await run(() async {
      final R result;
      try {
        result = await request();
      } catch (_) {
        if (generation != _generation) return;
        rethrow;
      }
      if (generation == _generation) apply(result);
    });
    if (generation == _generation) _fetching = false;
  }
}

/// Base controller for screens backed by a cursor/keyset-paginated data source.
///
/// A page that fails to load sets [failure] and keeps the [items] there are.
///
/// Subclasses implement [fetchNextPage] with the cursor from the previous
/// response (null on the first call).  The controller handles accumulation,
/// load-more, and pull-to-refresh.
///
/// ```dart
/// class ActivityController extends NimvelloCursorController<ActivityModel, String> {
///   @override
///   Future<CursorPage<ActivityModel, String>> fetchNextPage(String? cursor) =>
///       _service.getActivity(cursor: cursor);
/// }
///
/// // In the view:
/// Obx(() => ListView.builder(
///   itemCount: controller.items.length + (controller.hasMore ? 1 : 0),
///   itemBuilder: (ctx, i) {
///     if (i == controller.items.length) {
///       controller.loadMore();
///       return const LoadingIndicator();
///     }
///     return ActivityTile(activity: controller.items[i]);
///   },
/// ))
/// ```
abstract class NimvelloCursorController<T, C> extends NimvelloController
    with _PageLoading {
  final items = <T>[].obs;
  C? _nextCursor;
  bool _hasMore = true;

  bool get hasMore => _hasMore;

  /// Fetch the next page.  [cursor] is null on the first call and non-null
  /// on subsequent calls.  Implement in your subclass.
  Future<CursorPage<T, C>> fetchNextPage(C? cursor);

  @override
  void onInit() {
    super.onInit();
    reload();
  }

  /// Clears and reloads from the beginning.  Safe to call on pull-to-refresh.
  Future<void> reload() => _reload(() {
    _nextCursor = null;
    _hasMore = true;
    items.clear();
  });

  Future<void> loadMore() async {
    if (_fetching || !_hasMore) return;
    await _loadPage();
  }

  @override
  Future<void> _loadPage() {
    final cursor = _nextCursor;
    return _fetch(() => fetchNextPage(cursor), (result) {
      items.addAll(result.data);
      _nextCursor = result.nextCursor;
      _hasMore = result.hasMore;
    });
  }
}

/// Base controller for screens backed by a paginated data source.
///
/// A page that fails to load sets [failure] and keeps the [items] there are.
///
/// Subclasses implement [fetchPage] to call their repository.  The controller
/// handles paging state, incremental loading, and pull-to-refresh out of the
/// box.
///
/// Usage:
/// ```dart
/// class UsersController extends NimvelloPaginatedController<UserModel> {
///   @override
///   Future<PaginatedData<UserModel>> fetchPage(int page) =>
///       _service.getUsers(page: page);
/// }
///
/// // In the view:
/// Obx(() => ListView.builder(
///   itemCount: controller.items.length + (controller.hasMore ? 1 : 0),
///   itemBuilder: (ctx, i) {
///     if (i == controller.items.length) {
///       controller.loadMore();
///       return const LoadingIndicator();
///     }
///     return UserTile(user: controller.items[i]);
///   },
/// ))
/// ```
abstract class NimvelloPaginatedController<T> extends NimvelloController
    with _PageLoading {
  final items = <T>[].obs;
  int _currentPage = 1;
  int _lastPage = 1;

  bool get hasMore => _currentPage <= _lastPage;
  int get currentPage => _currentPage;
  int get lastPage => _lastPage;

  /// Fetch one page from the data source.  Implement in your subclass.
  Future<PaginatedData<T>> fetchPage(int page);

  @override
  void onInit() {
    super.onInit();
    reload();
  }

  /// Clears and reloads from page 1.  Safe to call on pull-to-refresh.
  ///
  /// Named `reload` (not `refresh`) to avoid shadowing
  /// `ListNotifier.refresh()` inherited from GetX.
  Future<void> reload() => _reload(() {
    _currentPage = 1;
    _lastPage = 1;
    items.clear();
  });

  Future<void> loadMore() async {
    if (_fetching || !hasMore) return;
    await _loadPage();
  }

  @override
  Future<void> _loadPage() {
    final page = _currentPage;
    return _fetch(() => fetchPage(page), (result) {
      items.addAll(result.data);
      _lastPage = result.lastPage;
      _currentPage = result.currentPage + 1;
    });
  }
}
