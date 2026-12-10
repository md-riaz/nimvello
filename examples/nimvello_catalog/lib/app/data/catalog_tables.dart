import 'package:nimvello_db/nimvello_db.dart';

import 'article.dart';

/// Binds a [DbTable] to the `articles` table. Kept in one place so every
/// caller (the cached repository's `cache`, tests) binds the exact same
/// `fromMap`/`toMap` pair.
DbTable<Article, String> articlesTable() {
  return NimvelloDb.table<Article, String>(
    table: 'articles',
    fromMap: Article.fromMap,
    toMap: (article) => article.toMap(),
  );
}
