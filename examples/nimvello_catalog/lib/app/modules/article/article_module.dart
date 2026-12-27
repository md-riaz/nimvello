import 'package:nimvello/nimvello.dart';
import 'package:nimvello_offline/nimvello_offline.dart';

import '../../data/article.dart';
import '../../data/articles_repository.dart';
import 'article_controller.dart';

/// Builds an [ArticleController] with its dependencies constructed
/// explicitly (constructor DI): the article id comes from the route
/// parameter of this page, and an already-known [Article]
/// (if the catalog page passed one via route arguments) seeds the page
/// instantly while [ArticleController.load] re-fetches it network-first.
class ArticleModule {
  static ArticleController controller() {
    final id = Nimvello.nav.parameters['id'] ?? '';
    final args = Nimvello.nav.arguments;
    final toggleSource = Get.find<ToggleConnectivitySource>();

    return ArticleController(
      articleId: id,
      repository: articlesRepository(toggleSource),
      initial: args is Article ? args : null,
    );
  }
}
