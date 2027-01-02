import 'contracts.dart';

/// Runs the two startup phases once each, the window phase first.
final class StartupGate implements StartupReadiness {
  StartupGate({
    required Future<void> Function() window,
    required Future<void> Function() services,
  }) : _runWindow = window,
       _runServices = services;

  final Future<void> Function() _runWindow;
  final Future<void> Function() _runServices;

  Future<void>? _window;
  Future<void>? _all;

  @override
  Future<void> windowReady() => _window ??= _runWindow();

  @override
  Future<void> ready() => _all ??= _runBoth();

  Future<void> _runBoth() async {
    await windowReady();
    await _runServices();
  }

  @override
  Future<void> startedReady() async {
    if (_window != null) await ready();
  }

  /// Waits for the phases in flight, without starting any.
  Future<void> settled() async {
    await _window;
    await _all;
  }
}
