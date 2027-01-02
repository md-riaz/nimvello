import 'dart:async';

import '../event.dart';
import '../ports.dart';
import '../service.dart';
import 'contracts.dart';
import 'startup_report.dart';

/// Owns the ways the app is activated from outside: the single instance and its
/// second launches, protocol links, and notification activations, with the
/// duplicate suppression they share.
final class ActivationController {
  ActivationController({
    required this._config,
    required this._singleInstance,
    required this._links,
    required this._events,
    required this._onSecondaryShow,
    required this._now,
  });

  final DesktopConfig _config;
  final SingleInstancePort? _singleInstance;
  final LinkPort? _links;
  final DesktopEventSink _events;

  /// Restores the window for a second launch.
  final Future<void> Function() _onSecondaryShow;
  final DateTime Function() _now;

  final Map<String, DateTime> _seen = {};
  StreamSubscription<Uri>? _subscription;

  /// Claims the single instance. Whether this process now owns it.
  Future<bool> claimInstance(StartupReport report) async {
    final port = _singleInstance;
    return _config.singleInstance &&
        port != null &&
        await report.attempt(
          'singleInstance',
          () => port.ensure(
            appId: _config.appId,
            arguments: _config.launchArguments,
            onSecondaryLaunch: _onSecondaryLaunch,
          ),
        );
  }

  /// Starts reporting links, the one that launched the app included.
  Future<bool> startLinks(StartupReport report) async {
    final port = _links;
    StreamSubscription<Uri>? subscription;
    final started =
        port != null &&
        await report.attempt('protocolLinks', () async {
          subscription = port.links.listen(
            _onLink,
            onError: (_) {
              /* degraded; stream stays open */
            },
          );
          final initial = await port.initialLink();
          if (initial != null) _onLink(initial);
          return true;
        });
    if (started) {
      _subscription = subscription;
    } else {
      await subscription?.cancel();
    }
    return started;
  }

  void reportNotification({
    required String id,
    required Map<String, Object?> data,
  }) {
    _activate(
      DesktopEvent(
        type: DesktopEventType.notificationActivation,
        id: id,
        data: data,
      ),
      key: 'notification:$id',
    );
  }

  Future<void> cancelSubscriptions() async => _subscription?.cancel();

  void _onSecondaryLaunch(List<String> arguments) {
    final exact = List<String>.unmodifiable(arguments);
    final link = _protocolLink(exact);
    if (link != null) {
      _activate(
        DesktopEvent(
          type: DesktopEventType.protocolActivation,
          id: link.toString(),
          arguments: exact,
          uri: link,
        ),
        key: 'link:$link',
      );
    } else {
      // Two launches with the same command line are two requests, so a
      // secondary launch is never treated as a duplicate.
      _events.emit(
        DesktopEvent(type: DesktopEventType.secondaryLaunch, arguments: exact),
      );
    }
    unawaited(_onSecondaryShow());
  }

  Uri? _protocolLink(List<String> arguments) {
    for (final argument in arguments) {
      final uri = Uri.tryParse(argument);
      if (uri != null &&
          uri.hasScheme &&
          _config.protocolSchemes.contains(uri.scheme.toLowerCase())) {
        return uri;
      }
    }
    return null;
  }

  void _onLink(Uri link) {
    _activate(
      DesktopEvent(
        type: DesktopEventType.protocolActivation,
        id: link.toString(),
        uri: link,
      ),
      key: 'link:$link',
    );
  }

  void _activate(DesktopEvent event, {required String key}) {
    final now = _now();
    _seen.removeWhere(
      (_, at) => now.difference(at) > _config.deduplicationWindow,
    );
    if (_seen.containsKey(key)) return;
    _seen[key] = now;
    _events.emit(event);
  }
}
