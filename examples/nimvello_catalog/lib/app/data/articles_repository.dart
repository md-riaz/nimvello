import 'package:nimvello/nimvello.dart';
import 'package:nimvello_db/nimvello_db.dart';
import 'package:nimvello_offline/nimvello_offline.dart';

import 'article.dart';
import 'catalog_tables.dart';
import 'mock_articles_remote_data_source.dart';

/// Builds the network-first [NimvelloCachedRepository] backing the catalog.
///
/// Kept in one place so every caller (both modules, tests) wires the exact
/// same pieces together: [MockArticlesRemoteDataSource] as the remote source
/// of truth, `articlesTable()` as the local read-through cache. Mirrors
/// `nimvello_chat`'s `*_tables.dart` helpers, which do the same thing for a
/// bound `NimvelloTable`.
///
/// [toggleSource] is passed in explicitly by the caller (each module's
/// factory, resolved from the composition root's `Get.put` in `main.dart`)
/// rather than resolved here via `Get.find` -- the data layer takes plain
/// constructor-injected dependencies, the same way `MockArticlesRemoteDataSource`
/// itself does.
NimvelloRepository<Article, String> articlesRepository(
  ToggleConnectivitySource toggleSource,
) {
  return NimvelloCachedRepository<Article, String>(
    remote: MockArticlesRemoteDataSource(toggleSource),
    cache: articlesTable(),
  );
}
