import 'package:flutter/services.dart';

/// Android foreground service categories and their API 34 manifest permissions.
enum VeloraAndroidForegroundServiceType {
  dataSync('dataSync', 'FOREGROUND_SERVICE_DATA_SYNC'),
  mediaPlayback('mediaPlayback', 'FOREGROUND_SERVICE_MEDIA_PLAYBACK'),
  phoneCall('phoneCall', 'FOREGROUND_SERVICE_PHONE_CALL');

  const VeloraAndroidForegroundServiceType(this.manifestName, this.permission);
  final String manifestName;
  final String permission;

  /// Additional prerequisite for API 34+ phone-call foreground services.
  List<String> get additionalPermissions => this == phoneCall
      ? const ['android.permission.MANAGE_OWN_CALLS']
      : const [];
}

/// Outcome of attempting to start foreground work.
sealed class VeloraAndroidForegroundStartResult {
  const VeloraAndroidForegroundStartResult();
}

class VeloraAndroidForegroundStarted
    extends VeloraAndroidForegroundStartResult {
  const VeloraAndroidForegroundStarted();
}

class VeloraAndroidBackgroundStartBlocked
    extends VeloraAndroidForegroundStartResult {
  const VeloraAndroidBackgroundStartBlocked(this.error);
  final Object error;
}

class VeloraAndroidForegroundStartFailed
    extends VeloraAndroidForegroundStartResult {
  const VeloraAndroidForegroundStartFailed(this.error);
  final Object error;
}

/// Runs a platform foreground-service start callback without leaking expected
/// Android 12+ background-start restrictions to callers.
class AndroidForegroundServiceGuard {
  const AndroidForegroundServiceGuard();

  Future<VeloraAndroidForegroundStartResult> start(
    Future<void> Function() startService,
  ) async {
    try {
      await startService();
      return const VeloraAndroidForegroundStarted();
    } on PlatformException catch (error) {
      if (_isBlocked(
        error.code,
        error.message ?? error.details?.toString() ?? '',
      )) {
        return VeloraAndroidBackgroundStartBlocked(error);
      }
      return VeloraAndroidForegroundStartFailed(error);
    } on Object catch (error) {
      if (_isBlocked(error.runtimeType.toString(), error.toString())) {
        return VeloraAndroidBackgroundStartBlocked(error);
      }
      return VeloraAndroidForegroundStartFailed(error);
    }
  }

  bool _isBlocked(String code, String message) {
    final value = '$code $message'.toLowerCase();
    return value.contains('foregroundservicestartnotallowed') ||
        value.contains('background start not allowed');
  }
}

/// Configuration guidance for a quiet, persistent foreground notification.
/// Use [repost] after Android 14+ dismissals; [exitActionId] identifies the
/// explicit user action that should stop the service.
class VeloraAndroidOngoingNotification {
  const VeloraAndroidOngoingNotification({
    this.onlyAlertOnce = true,
    this.exitActionId = 'velora_exit',
    this.onDismissed,
  });

  final bool onlyAlertOnce;
  final String exitActionId;
  final Future<void> Function()? onDismissed;

  Future<void> repost() async => onDismissed?.call();

  /// Returns true when the activation requests a clean service exit.
  bool handlesExit(String? actionId) => actionId == exitActionId;
}
