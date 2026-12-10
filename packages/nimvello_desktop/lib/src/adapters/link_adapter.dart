import 'package:app_links/app_links.dart';

import '../ports.dart';

/// [LinkPort] over `app_links`.
class AppLinksAdapter implements LinkPort {
  AppLinksAdapter();

  final AppLinks _appLinks = AppLinks();

  @override
  Future<Uri?> initialLink() => _appLinks.getInitialLink();

  @override
  Stream<Uri> get links => _appLinks.uriLinkStream;
}
