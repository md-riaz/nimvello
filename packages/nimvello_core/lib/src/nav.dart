import 'package:get/get.dart';

/// Moves between the app's pages by name. `Nimvello.nav` returns it.
///
/// Take it in the constructor of a class you test, and install a `FakeNav` from
/// `package:nimvello/testing.dart` with `Nimvello.testBoot(nav: FakeNav())`.
///
/// The one [Nimvello.boot] registers uses the navigator of `Get.key`: give your
/// `MaterialApp` `navigatorKey: Get.key`, or use a `GetMaterialApp`.
abstract interface class NimvelloNav {
  /// The navigator of `Get.key`, which [Nimvello.boot] registers by default.
  factory NimvelloNav() = _GetNav;

  /// Whether a page can be opened now, such as once the navigator is mounted.
  ///
  /// A notification tap that arrives earlier waits, and asks again after each
  /// frame, so draw one when this turns `true`.
  bool get isReady;

  /// Opens [route] on top of the open page.
  ///
  /// Returns `null`, and does nothing, when [route] is already open. Otherwise
  /// the future completes when the new page closes, with the value given to
  /// [back], or with `null` when there is none.
  ///
  /// Throws a [NavigationException] when no navigator is mounted.
  Future<T?>? to<T>(String route, {Object? arguments});

  /// [to], but the new page replaces the open one.
  Future<T?>? off<T>(String route, {Object? arguments});

  /// Opens [route] and closes every other page.
  ///
  /// Throws a [NavigationException] when no navigator is mounted.
  Future<T?>? offAll<T>(String route, {Object? arguments});

  /// Closes the page, dialog or sheet on top and hands [result] to whoever
  /// opened it. Does nothing when there is nothing to go back to.
  ///
  /// Throws a [NavigationException] when no navigator is mounted.
  void back<T>({T? result});

  /// The arguments the open page was opened with, or `null`. An app with a
  /// `MaterialApp` needs `navigatorObservers: [GetObserver(null, Get.routing)]`.
  Object? get arguments;

  /// The parameters in the path and query of the open route, such as `id` of
  /// `/posts/:id`. Only the `GetPage` routes of a `GetMaterialApp` fill them.
  Map<String, String?> get parameters;
}

/// A page could not be opened or closed because no navigator is mounted.
class NavigationException implements Exception {
  /// The route that was to be opened, or `null` for [NimvelloNav.back].
  final String? route;

  const NavigationException([this.route]);

  @override
  String toString() =>
      'NavigationException: no navigator is mounted to '
      '${route == null ? 'go back' : 'open $route'}. Give the MaterialApp '
      'navigatorKey: Get.key, and navigate after runApp. In a test without '
      'widgets, use Nimvello.testBoot(nav: FakeNav()).';
}

class _GetNav implements NimvelloNav {
  @override
  bool get isReady {
    try {
      return Get.key.currentState != null;
    } catch (_) {
      // Without a widgets binding there is no navigator either.
      return false;
    }
  }

  @override
  Future<T?>? to<T>(String route, {Object? arguments}) {
    _requireNavigator(route);
    return Get.toNamed<T>(route, arguments: arguments);
  }

  @override
  Future<T?>? off<T>(String route, {Object? arguments}) {
    _requireNavigator(route);
    return Get.offNamed<T>(route, arguments: arguments);
  }

  @override
  Future<T?>? offAll<T>(String route, {Object? arguments}) {
    _requireNavigator(route);
    return Get.offAllNamed<T>(route, arguments: arguments);
  }

  @override
  void back<T>({T? result}) {
    _requireNavigator(null);
    Get.back<T>(result: result);
  }

  @override
  Object? get arguments => Get.arguments;

  @override
  Map<String, String?> get parameters => Map.unmodifiable(Get.parameters);

  /// GetX throws a `String` without a navigator, and in test mode does nothing.
  void _requireNavigator(String? route) {
    if (!isReady) throw NavigationException(route);
  }
}
