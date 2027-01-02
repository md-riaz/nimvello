import 'contracts.dart';

/// What one startup phase could not set up.
final class StartupReport {
  StartupReport(this._disposal);

  final DisposalState _disposal;

  /// Why a capability is off, keyed by capability name.
  final Map<String, String> problems = {};

  /// Runs one setup step, recording why it failed. Does nothing once disposed.
  Future<bool> attempt(String name, Future<bool> Function() body) async {
    if (_disposal.isDisposed) return false;
    try {
      final ok = await body();
      if (!ok) problems[name] = 'Not supported on this platform.';
      return ok;
    } on Object catch (error) {
      problems[name] = '$error';
      return false;
    }
  }
}
