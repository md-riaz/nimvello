import '../ports.dart';
import '../service.dart';
import 'contracts.dart';
import 'startup_report.dart';

/// Owns launching at login.
final class AutoStartController {
  AutoStartController({
    required this._config,
    required this._port,
    required this._startup,
    required this._capabilities,
  });

  final DesktopConfig _config;
  final AutoStartPort? _port;
  final StartupReadiness _startup;
  final CapabilityReporter _capabilities;

  bool _ready = false;

  bool get isReady => _ready;

  Future<void> setUp(StartupReport report) async {
    final port = _port;
    _ready =
        port != null &&
        await report.attempt(
          'autoStart',
          () => port.setup(
            appId: _config.appId,
            appName: _config.appName,
            arguments: [_config.autoStartArgument],
          ),
        );
  }

  Future<void> setEnabled(bool enabled) async {
    await _startup.startedReady();
    final port = _port;
    if (port == null || !_ready) {
      final problem = _capabilities.capabilities.problems['autoStart'];
      throw UnsupportedError(
        'Auto-start is not available${problem == null ? '' : ': $problem'}',
      );
    }
    await port.setEnabled(enabled);
  }

  Future<bool> isEnabled() async {
    await _startup.startedReady();
    final port = _port;
    if (port == null || !_ready) return false;
    return port.isEnabled();
  }
}
