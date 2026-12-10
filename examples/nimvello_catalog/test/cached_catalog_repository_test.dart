import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello/nimvello.dart';
import 'package:nimvello_catalog/app/data/article.dart';
import 'package:nimvello_catalog/app/data/catalog_schema.dart';
import 'package:nimvello_catalog/app/data/catalog_tables.dart';
import 'package:nimvello_catalog/app/data/mock_articles_remote_data_source.dart';
import 'package:nimvello_catalog/main.dart';
import 'package:nimvello_db/nimvello_db.dart';
import 'package:nimvello_offline/nimvello_offline.dart';

/// Proves the demo's whole network-first read loop end to end, using the
/// app's own schema/tables/mock-remote code (not a re-implementation of it)
/// against an in-memory drift database -- exactly the way `nimvello_db`'s own
/// `CachedRepository` test suite does.
void main() {
  late AppDatabase db;
  late ToggleConnectivitySource toggleSource;
  late CachedRepository<Article, String> repository;

  Future<void> setUpWith({required bool online}) async {
    Get.testMode = true;

    // The same NimvelloDbPlugin wiring the real app boots, minus GetX
    // permanence -- an in-memory drift executor keeps this hermetic and fast.
    db = await AppDatabase(
      databaseName: ':memory:',
      version: 1,
      migrations: [CreateCatalogSchema()],
      executor: NativeDatabase.memory(),
    ).open();
    Get.put<AppDatabase>(db);

    // The demo's toggle, flippable without touching a real network or
    // airplane mode -- exactly what the catalog page's Switch does.
    toggleSource = ToggleConnectivitySource(online: online);

    repository = CachedRepository<Article, String>(
      remote: MockArticlesRemoteDataSource(toggleSource),
      cache: articlesTable(),
    );
  }

  tearDown(() async {
    Get.reset();
    toggleSource.dispose();
    await db.close();
  });

  testWidgets('catalog app renders with its design tokens', (tester) async {
    await setUpWith(online: false);
    Get.put<ToggleConnectivitySource>(toggleSource);
    Get.put<ConnectivityService>(
      await ConnectivityService(toggleSource).init(),
    );
    await tester.pumpWidget(const NimvelloCatalogApp());
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.text('Nimvello Catalog'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 500));
  });

  test('online: index() returns the remote articles and populates the local '
      'cache table', () async {
    await setUpWith(online: true);

    final items = await repository.index();

    expect(items, isNotEmpty);
    expect(items.first, isA<Article>());

    final cachedCount = await articlesTable().count();
    expect(cachedCount, items.length);

    final cachedRows = await articlesTable().all();
    expect(cachedRows.map((a) => a.id), containsAll(items.map((a) => a.id)));
  });

  test('offline fallback: once the cache has been populated by an online '
      'index(), a subsequent offline index() serves the cached articles '
      'instead of throwing', () async {
    await setUpWith(online: true);

    final onlineItems = await repository.index();
    expect(onlineItems, isNotEmpty);

    // Flip offline -- the mock remote now throws a connection
    // DioException, which CachedRepository's defaultIsOfflineError
    // recognizes, falling back to the cache instead of rethrowing.
    toggleSource.setOnline(false);

    final offlineItems = await repository.index();

    expect(offlineItems, isNotEmpty);
    expect(
      offlineItems.map((a) => a.id).toSet(),
      onlineItems.map((a) => a.id).toSet(),
    );
  });

  test('offline, empty cache: index() returns an empty list rather than '
      'throwing, since the cache itself is empty', () async {
    await setUpWith(online: false);

    final items = await repository.index();

    expect(items, isEmpty);
  });

  test('online, 404: show() for an id the mock remote does not recognize '
      'rethrows instead of falling back to the cache, even though the cache '
      'was already populated by a prior online index()', () async {
    await setUpWith(online: true);

    // Populate the cache with a successful online index() first, so
    // there's cached data available to (wrongly) fall back to if the 404
    // were ever mis-classified as "offline".
    final onlineItems = await repository.index();
    expect(onlineItems, isNotEmpty);

    // MockArticlesRemoteDataSource.show() throws a `badResponse`
    // DioException (a well-formed 404) for any unrecognized id -- this is
    // not one of defaultIsOfflineError's offline types, so
    // CachedRepository must rethrow it rather than serving
    // (nonexistent) cached data for it.
    expect(
      () => repository.show('does-not-exist'),
      throwsA(
        isA<DioException>().having(
          (e) => e.type,
          'type',
          DioExceptionType.badResponse,
        ),
      ),
    );
  });
}
