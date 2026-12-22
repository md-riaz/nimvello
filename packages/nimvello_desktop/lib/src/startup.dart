import 'package:flutter/services.dart';

import 'ports.dart';

/// What the app is doing before its first frame, for the native startup window.
///
/// The set is fixed, so that no user data can end up in a window that shows
/// before the user is known. The runner supplies the text for each value.
///
/// The order is part of the native API: see `NimvelloStartupText` in
/// `windows/include/nimvello_desktop/startup.h`.
enum StartupStage { starting, loadingData, restoringSession, almostReady }

/// Talks to the native startup window of a Windows runner.
///
/// It works before `Nimvello.boot`, because it needs only an initialized
/// `WidgetsFlutterBinding`:
///
/// ```dart
/// const startup = DesktopStartup();
/// await startup.setStage(StartupStage.loadingData);
/// try {
///   await Nimvello.boot(config: config, plugins: plugins);
/// } on Object {
///   await startup.reportFailure();
///   rethrow;
/// }
/// ```
///
/// Every call does nothing on other platforms, in tests, and in a runner that
/// does not call `NimvelloStartupBegin`.
class DesktopStartup implements StartupPort {
  const DesktopStartup({this._channel = const MethodChannel(channelName)});

  /// The channel of the package's native Windows plugin.
  static const channelName = 'nimvello_desktop/windows';

  final MethodChannel _channel;

  /// Shows the runner's text for [stage] in the startup window.
  Future<void> setStage(StartupStage stage) => _invoke('setStage', stage.index);

  /// Shows that the app could not start, with buttons to try again or exit.
  ///
  /// The startup window closes at the first frame in any case, so an app that
  /// shows its own error page does not need this.
  Future<void> reportFailure() => _invoke<void>('reportFailure');

  @override
  Future<void> setStartHidden(bool hidden) =>
      _invoke<void>('setStartHidden', hidden);

  @override
  Future<bool> isHidden() async => await _invoke<bool>('isHidden') ?? false;

  Future<T?> _invoke<T>(String method, [Object? arguments]) async {
    try {
      return await _channel.invokeMethod<T>(method, arguments);
    } on MissingPluginException {
      return null;
    }
  }
}
