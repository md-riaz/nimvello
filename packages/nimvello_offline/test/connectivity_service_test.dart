import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello_offline/nimvello_offline.dart';

void main() {
  test('reflects the initial state and updates on changes', () async {
    final source = ToggleConnectivitySource(online: true);
    final service = await ConnectivityService(source).init();
    expect(service.isOnline.value, isTrue);

    source.setOnline(false);
    await Future<void>.delayed(Duration.zero);
    expect(service.isOnline.value, isFalse);

    service.onClose();
  });

  test('calls onOnline only from offline to online', () async {
    final source = ToggleConnectivitySource(online: false);
    final service = await ConnectivityService(source).init();
    var calls = 0;
    service.onOnline(() async => calls++);

    for (final online in [false, true, true]) {
      source.setOnline(online);
      await Future<void>.delayed(Duration.zero);
    }
    expect(calls, 1);

    service.onClose();
  });
}
