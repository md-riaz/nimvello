import 'package:desktop_readiness/src/diagnostics/diagnostics_log.dart';
import 'package:desktop_readiness/src/services/realtime_readiness_scenario.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello_realtime/nimvello_realtime.dart';

Future<void> settle() async {
  for (var i = 0; i < 30; i++) {
    await Future<void>.value();
  }
}

void main() {
  test(
    'restores subscriptions and recovers history after offline and resume',
    () async {
      final connection = SimulatedPackageConnection();
      final diagnostics = ReadinessDiagnosticsLog();
      final subscriptions = <String>[];
      final scenario = RealtimeReadinessScenario(
        connection: connection,
        diagnostics: diagnostics,
        subscribe: (topic, parameters) async => subscriptions.add(topic),
        unsubscribe: (topic) async {},
      );
      addTearDown(() async {
        await scenario.client.close();
        await diagnostics.dispose();
      });

      RealtimeMessage event(String id) => RealtimeMessage(
        id: id,
        topic: 'work-items',
        cursor: id,
        data: const {},
      );

      await scenario.start(online: true);
      await settle();
      expect(connection.state, RealtimeState.connected);
      expect(subscriptions, ['work-items']);

      final first = event('1');
      scenario.history.add(first);
      connection.emit(first);
      await settle();
      expect(scenario.acceptedIds, {'1'});
      expect(scenario.cursor, isNull);

      scenario.client.offline();
      final missed = event('2');
      scenario.history.add(missed);
      connection.emit(missed);
      await settle();
      expect(scenario.acceptedIds, {'1'});
      expect(connection.state, RealtimeState.paused);

      scenario.client.online();
      await settle();
      expect(subscriptions, ['work-items', 'work-items']);
      expect(scenario.acceptedIds, {'1', '2'});
      expect(scenario.cursor, '2');

      scenario.history.add(event('3'));
      scenario.client.resume();
      await settle();
      expect(subscriptions, ['work-items', 'work-items', 'work-items']);
      expect(scenario.acceptedIds, {'1', '2', '3'});
      expect(scenario.cursor, '3');
    },
  );

  test(
    'starting offline waits for online before restoring and recovering',
    () async {
      final connection = SimulatedPackageConnection();
      final diagnostics = ReadinessDiagnosticsLog();
      var subscriptions = 0;
      final scenario = RealtimeReadinessScenario(
        connection: connection,
        diagnostics: diagnostics,
        subscribe: (topic, parameters) async {
          subscriptions++;
        },
        unsubscribe: (topic) async {},
      );
      addTearDown(() async {
        await scenario.client.close();
        await diagnostics.dispose();
      });
      await scenario.start(online: false);
      await settle();
      expect(connection.state, RealtimeState.paused);
      expect(subscriptions, 0);
      scenario.client.resume();
      expect(connection.state, RealtimeState.paused);
      scenario.client.online();
      await settle();
      expect(subscriptions, 1);
    },
  );
}
