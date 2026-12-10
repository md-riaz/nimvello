import 'package:flutter/services.dart';

/// Android foreground service categories and their API 34 manifest permissions.
enum AndroidForegroundServiceType {
  dataSync('dataSync', 'FOREGROUND_SERVICE_DATA_SYNC'),
  mediaPlayback('mediaPlayback', 'FOREGROUND_SERVICE_MEDIA_PLAYBACK'),
  phoneCall('phoneCall', 'FOREGROUND_SERVICE_PHONE_CALL');

  const AndroidForegroundServiceType(this.manifestName, this.permission);
  final String manifestName;
  final String permission;

  /// Additional prerequisite for API 34+ phone-call foreground services.
  List<String> get additionalPermissions => this == phoneCall
      ? const ['android.permission.MANAGE_OWN_CALLS']
      : const [];
}

/// Outcome of attempting to start foreground work.
sealed class AndroidForegroundStartResult {
  const AndroidForegroundStartResult();
}

class AndroidForegroundStarted extends AndroidForegroundStartResult {
  const AndroidForegroundStarted();
}

class AndroidBackgroundStartBlocked extends AndroidForegroundStartResult {
  const AndroidBackgroundStartBlocked(this.error);
  final Object error;
}

class AndroidForegroundStartFailed extends AndroidForegroundStartResult {
  const AndroidForegroundStartFailed(this.error);
  final Object error;
}

/// Runs a platform foreground-service start callback without leaking expected
/// Android 12+ background-start restrictions to callers.
class AndroidForegroundServiceGuard {
  const AndroidForegroundServiceGuard();

  Future<AndroidForegroundStartResult> start(
    Future<void> Function() startService,
  ) async {
    try {
      await startService();
      return const AndroidForegroundStarted();
    } on PlatformException catch (error) {
      if (_isBlocked(
        error.code,
        error.message ?? error.details?.toString() ?? '',
      )) {
        return AndroidBackgroundStartBlocked(error);
      }
      return AndroidForegroundStartFailed(error);
    } on Object catch (error) {
      if (_isBlocked(error.runtimeType.toString(), error.toString())) {
        return AndroidBackgroundStartBlocked(error);
      }
      return AndroidForegroundStartFailed(error);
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
class AndroidOngoingNotification {
  const AndroidOngoingNotification({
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

typedef NimvelloAndroidForegroundServiceType = AndroidForegroundServiceType;
typedef NimvelloAndroidForegroundStartResult = AndroidForegroundStartResult;
typedef NimvelloAndroidForegroundStarted = AndroidForegroundStarted;
typedef NimvelloAndroidBackgroundStartBlocked = AndroidBackgroundStartBlocked;
typedef NimvelloAndroidForegroundStartFailed = AndroidForegroundStartFailed;
typedef NimvelloAndroidOngoingNotification = AndroidOngoingNotification;
