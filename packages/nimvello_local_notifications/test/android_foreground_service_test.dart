import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello_local_notifications/nimvello_local_notifications.dart';

void main() {
  const guard = AndroidForegroundServiceGuard();

  test('reports a successful start', () async {
    final result = await guard.start(() async {});
    expect(result, isA<NimvelloAndroidForegroundStarted>());
  });

  test('classifies Android background start restriction', () async {
    final result = await guard.start(() async {
      throw PlatformException(
        code: 'ForegroundServiceStartNotAllowedException',
      );
    });
    expect(result, isA<NimvelloAndroidBackgroundStartBlocked>());
  });

  test('returns other platform failures instead of throwing', () async {
    final result = await guard.start(() async {
      throw PlatformException(code: 'other', message: 'failure');
    });
    expect(result, isA<NimvelloAndroidForegroundStartFailed>());
  });

  test('reposts when dismissed and recognizes the exit action', () async {
    _repostCount = 0;
    const config = NimvelloAndroidOngoingNotification(
      exitActionId: 'stop_service',
      onDismissed: _repost,
    );
    await config.repost();
    expect(_repostCount, 1);
    expect(config.onlyAlertOnce, isTrue);
    expect(config.handlesExit('stop_service'), isTrue);
    expect(config.handlesExit('other'), isFalse);
  });

  test('phoneCall exposes Android 14 manifest prerequisites', () {
    expect(
      NimvelloAndroidForegroundServiceType.phoneCall.manifestName,
      'phoneCall',
    );
    expect(
      NimvelloAndroidForegroundServiceType.phoneCall.permission,
      'FOREGROUND_SERVICE_PHONE_CALL',
    );
    expect(
      NimvelloAndroidForegroundServiceType.phoneCall.additionalPermissions,
      contains('android.permission.MANAGE_OWN_CALLS'),
    );
  });
}

var _repostCount = 0;
Future<void> _repost() async => _repostCount++;
