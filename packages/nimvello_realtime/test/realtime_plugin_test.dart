import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello/nimvello.dart';
import 'package:nimvello_realtime/nimvello_realtime.dart';
import 'package:nimvello_realtime/testing.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(Nimvello.reset);

  test('the plugin registers WebSocket connections', () async {
    await Nimvello.testBoot(plugins: [const NimvelloRealtimePlugin()]);

    expect(NimvelloRealtime.realtime, isA<WebSocketRealtime>());
  });

  test('testBoot installs a fake that the test drives', () async {
    final realtime = FakeRealtime();
    await Nimvello.testBoot(
      plugins: [NimvelloRealtimePlugin(realtime: realtime)],
    );

    final connection = NimvelloRealtime.realtime.connection(
      endpoint: Uri.parse('wss://example.com/events'),
    );
    final frames = <Object>[];
    connection.messages.listen(frames.add);
    connection.connect();
    expect(connection.state, RealtimeState.connecting);
    realtime.connections.single.open();
    realtime.connections.single.receive('hello');
    connection.send('outgoing');
    await pumpEventQueue();

    expect(frames, ['hello']);
    expect(realtime.connections.single.sent, ['outgoing']);
    await connection.close();
    expect(connection.state, RealtimeState.closed);
  });

  test('the fake fails as the contract does', () async {
    final connection = FakeRealtimeConnection();

    expect(
      () => connection.send('early'),
      throwsA(
        isA<RealtimeException>().having(
          NimvelloFailure.from,
          'failure',
          isA<NetworkFailure>(),
        ),
      ),
    );
    connection.connect();
    connection.fail(RealtimeFailure.unauthorized);
    connection.open();
    expect(connection.state, RealtimeState.unauthorized);
  });

  test('a fake that gave up retrying is closed for good', () async {
    final connection = FakeRealtimeConnection();
    final errors = <RealtimeFailure>[];
    connection.errors.listen(errors.add);
    connection.connect();
    connection.open();

    connection.fail(RealtimeFailure.retryLimit);
    connection.reconnect();
    connection.open();
    await pumpEventQueue();

    expect(connection.state, RealtimeState.closed);
    expect(errors, [RealtimeFailure.retryLimit]);
    expect(() => connection.send('x'), throwsA(isA<RealtimeException>()));
    expect(connection.sent, isEmpty);
  });
}
