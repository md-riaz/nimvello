import 'dart:collection';

import 'package:nimvello_core/nimvello_core.dart';

/// Which method of [NimvelloNav] a [NavCall] records.
enum NavAction { to, off, offAll, back }

/// One call to a [FakeNav]. Calls with the same values are equal.
final class NavCall {
  const NavCall.to(String this.route, {this.arguments})
    : action = NavAction.to,
      result = null;

  const NavCall.off(String this.route, {this.arguments})
    : action = NavAction.off,
      result = null;

  const NavCall.offAll(String this.route, {this.arguments})
    : action = NavAction.offAll,
      result = null;

  const NavCall.back({this.result})
    : action = NavAction.back,
      route = null,
      arguments = null;

  final NavAction action;

  /// `null` for [NavAction.back].
  final String? route;
  final Object? arguments;

  /// What [NimvelloNav.back] was given.
  final Object? result;

  @override
  bool operator ==(Object other) =>
      other is NavCall &&
      other.action == action &&
      other.route == route &&
      other.arguments == arguments &&
      other.result == result;

  @override
  int get hashCode => Object.hash(action, route, arguments, result);

  @override
  String toString() => action == NavAction.back
      ? 'NavCall.back(result: $result)'
      : 'NavCall.${action.name}($route, arguments: $arguments)';
}

/// A [NimvelloNav] that records where the app wanted to go, and needs no
/// navigator.
///
/// ```dart
/// final nav = FakeNav(results: {'/pick': 'photos'});
/// await Nimvello.testBoot(nav: nav);
/// // ...
/// expect(nav.calls, [const NavCall.to('/pick')]);
/// ```
///
/// It keeps no page stack: it never ignores a route as already open, and
/// [arguments] and [parameters] stay as the test sets them.
class FakeNav implements NimvelloNav {
  FakeNav({
    this.arguments,
    this.parameters = const {},
    this.isReady = true,
    Map<String, Object?> results = const {},
  }) : results = Map.of(results);

  /// Set to `false` to make a notification tap wait, as before the app is on
  /// screen. Calls are recorded either way.
  @override
  bool isReady;

  @override
  Object? arguments;

  @override
  Map<String, String?> parameters;

  /// What the page of a route answers with. A route that is not here answers
  /// with `null`, like a page closed without a result.
  final Map<String, Object?> results;

  final _calls = <NavCall>[];

  late final List<NavCall> calls = UnmodifiableListView(_calls);

  @override
  Future<T?>? to<T>(String route, {Object? arguments}) =>
      _open<T>(NavCall.to(route, arguments: arguments));

  @override
  Future<T?>? off<T>(String route, {Object? arguments}) =>
      _open<T>(NavCall.off(route, arguments: arguments));

  @override
  Future<T?>? offAll<T>(String route, {Object? arguments}) =>
      _open<T>(NavCall.offAll(route, arguments: arguments));

  @override
  void back<T>({T? result}) => _calls.add(NavCall.back(result: result));

  Future<T?> _open<T>(NavCall call) {
    _calls.add(call);
    return Future<T?>.value(results[call.route] as T?);
  }
}
