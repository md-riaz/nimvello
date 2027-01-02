import '../overlay/overlay_hud.dart';
import 'async.dart';
import 'contracts.dart';
import 'startup_report.dart';

/// Owns the floating overlay and whether it is set up.
final class OverlayController {
  OverlayController({
    required this._port,
    required this._startup,
    required this._capabilities,
  });

  final OverlayHudPort? _port;
  final StartupReadiness _startup;
  final CapabilityReporter _capabilities;

  bool _ready = false;

  bool get isReady => _ready;

  bool get isVisible => _ready && (_port?.isVisible ?? false);

  OverlayHudState? get state => _ready ? _port?.currentState : null;

  Future<void> setUp(StartupReport report) async {
    final port = _port;
    _ready = port != null && await report.attempt('overlay', port.setup);
  }

  Future<void> show(OverlayHudState state) async {
    final port = await _requirePort();
    await port.show(state);
  }

  Future<void> update(OverlayHudState state) async {
    final port = await _requirePort();
    await port.update(state);
  }

  Future<void> setLevel(double? level) async {
    final port = await _requirePort();
    await port.setLevel(clampOverlayUnit(level));
  }

  Future<void> hide() async {
    await _startup.startedReady();
    if (!_ready) return;
    await _port?.hide();
  }

  Future<void> dispose() async {
    await ignoreErrors(() async => _port?.dispose());
    _ready = false;
  }

  Future<OverlayHudPort> _requirePort() async {
    await _startup.startedReady();
    final port = _port;
    if (port == null || !_ready) {
      final problem = _capabilities.capabilities.problems['overlay'];
      throw UnsupportedError(
        'Overlay is not available${problem == null ? '' : ': $problem'}',
      );
    }
    return port;
  }
}
