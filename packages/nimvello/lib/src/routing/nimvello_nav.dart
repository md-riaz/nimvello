import 'package:get/get.dart';

import 'nimvello_route_guard.dart';

class NimvelloNav extends GetxService {
  Future<T?>? to<T>(String route, {dynamic arguments}) {
    return Get.toNamed<T>(route, arguments: arguments);
  }

  Future<T?>? off<T>(String route, {dynamic arguments}) {
    return Get.offNamed<T>(route, arguments: arguments);
  }

  Future<T?>? offAll<T>(String route, {dynamic arguments}) {
    return Get.offAllNamed<T>(route, arguments: arguments);
  }

  void back<T>({T? result}) => Get.back<T>(result: result);

  /// Wraps [guards] in a [NimvelloMiddleware] list ready for [GetPage.middlewares].
  ///
  /// ```dart
  /// GetPage(
  ///   name: '/dashboard',
  ///   page: () => DashboardPage(),
  ///   middlewares: Nimvello.nav.guard([NimvelloAuthGuard()]),
  /// )
  /// ```
  List<GetMiddleware> guard(List<NimvelloRouteGuard> guards) => [
    NimvelloMiddleware(guards: guards),
  ];

  /// Shorthand: require the user to be authenticated.
  List<GetMiddleware> get authOnly => guard(const [NimvelloAuthGuard()]);

  /// Shorthand: require the user to be a guest (not authenticated).
  List<GetMiddleware> guestOnly({String authenticatedRoute = '/'}) =>
      guard([NimvelloGuestGuard(authenticatedRoute: authenticatedRoute)]);
}
