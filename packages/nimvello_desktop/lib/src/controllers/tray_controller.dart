import 'dart:async';

import '../ports.dart';
import '../service.dart';
import 'contracts.dart';
import 'startup_report.dart';

/// Owns the tray icon and whether it exists.
final class TrayController {
  TrayController({
    required this._config,
    required this._port,
    required this._startup,
    required this._onShow,
    required this._onQuit,
  });

  /// The tray of `DesktopConfig.tray`.
  final TrayConfig? _config;
  final TrayPort? _port;
  final StartupReadiness _startup;
  final Future<void> Function() _onShow;
  final Future<void> Function() _onQuit;

  bool _ready = false;
  final Completer<void> _settled = Completer<void>();

  /// Whether the icon exists.
  bool get isReady => _ready;

  /// Whether an icon is expected and its setup has not finished yet.
  bool get isPending =>
      _config != null && _port != null && !_settled.isCompleted;

  /// Completes when the setup has succeeded or failed.
  Future<void> get settled => _settled.future;

  Future<void> setUp(StartupReport report) async {
    final port = _port;
    final config = _config;
    _ready =
        port != null &&
        config != null &&
        await report.attempt(
          'tray',
          () => port.setup(
            config: config,
            onActivate: _show,
            onShow: _show,
            onQuit: _quit,
          ),
        );

    if (_ready && config!.customItems.isNotEmpty) {
      await report.attempt('trayMenuItems', () async {
        await port!.setMenuItems(
          showLabel: config.showLabel,
          quitLabel: config.quitLabel,
          items: config.customItems,
          onShow: _show,
          onQuit: _quit,
        );
        return true;
      });
    }
    if (!_settled.isCompleted) _settled.complete();
  }

  Future<void> setIcon(String assetPath, {bool? isTemplate}) async {
    final port = await _requirePort();
    await port.setIcon(assetPath, isTemplate: isTemplate);
  }

  Future<void> setTooltip(String? tooltip) async {
    final port = await _requirePort();
    await port.setTooltip(tooltip);
  }

  Future<void> setMenuItems(List<TrayMenuItem> items) async {
    final port = await _requirePort();
    final config = _config;
    if (config == null) {
      throw UnsupportedError('Tray is not available');
    }
    await port.setMenuItems(
      showLabel: config.showLabel,
      quitLabel: config.quitLabel,
      items: items,
      onShow: _show,
      onQuit: _quit,
    );
  }

  /// Takes the icon down. [isReady] stays as it was until [dispose], so a close
  /// request that arrives while the window detaches still hides it.
  Future<void> removeIcon() async => _port?.dispose();

  void dispose() => _ready = false;

  Future<TrayPort> _requirePort() async {
    await _startup.startedReady();
    final port = _port;
    if (port == null || !_ready) {
      throw UnsupportedError('Tray is not available');
    }
    return port;
  }

  void _show() => unawaited(_onShow());

  void _quit() => unawaited(_onQuit());
}
