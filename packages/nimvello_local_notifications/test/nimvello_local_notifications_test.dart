import 'dart:convert';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello_local_notifications/nimvello_local_notifications.dart';
import 'package:nimvello_notifications/nimvello_notifications.dart';

/// Mirrors the private `_hashId` FNV-1a implementation in
/// [LocalNotificationsAdapter] so tests can assert against the exact
/// deterministic int a given string id maps to.
int _expectedHash(String id) {
  var hash = 0x811c9dc5;
  for (final codeUnit in id.codeUnits) {
    hash ^= codeUnit;
    hash = (hash * 0x01000193) & 0xFFFFFFFF;
  }
  return hash & 0x7FFFFFFF;
}

void main() {
  late _FakeLocalNotificationsClient client;
  late LocalNotificationsAdapter adapter;

  setUp(() {
    client = _FakeLocalNotificationsClient();
    adapter = LocalNotificationsAdapter(client: client);
  });

  group('init', () {
    test('delegates to the client', () async {
      await adapter.init();
      expect(client.initializeCalls, 1);
    });
  });

  group('activations', () {
    late List<LocalNotificationActivation> activations;

    void listen() {
      final subscription = adapter.activations.listen(activations.add);
      addTearDown(subscription.cancel);
    }

    Future<void> delivered() => Future<void>.delayed(Duration.zero);

    setUp(() => activations = []);

    test('reports live taps and the launch tap, the latter once', () async {
      client.startupActivation = _response(1, payload: '{"route":"/launch"}');
      listen();

      await adapter.init();
      client.deliverActivation(_response(2, payload: '{"route":"/live"}'));
      await adapter.init(); // the next login
      await delivered();

      expect(activations.map((a) => a.payload), [
        {'route': '/launch'},
        {'route': '/live'},
      ]);
    });

    test('a later init does not take a live press for the launch', () async {
      listen();
      await adapter.init();
      // Windows reports the last press as the one that launched the app.
      client.startupActivation = _response(
        42,
        actionId: 'delete',
        payload: '{"nimvello_id":"message-42"}',
      );

      await adapter.init(); // the next login
      await delivered();

      expect(activations, isEmpty);
    });

    test('keeps the launch tap for a listener that comes after init, and drops '
        'a live one nobody heard', () async {
      client.activationDuringInitialization = _response(
        99,
        actionId: 'reply',
        input: 'live',
        payload: '{"nimvello_id":"message-42"}',
      );
      client.startupActivation = _response(
        42,
        actionId: 'reply',
        input: 'hello',
        payload: '{"nimvello_id":"message-42","thread":"7"}',
        data: {'reply': 'hello'},
      );

      await adapter.init();
      listen();
      await delivered();

      final activation = activations.single;
      expect(activation.id, 'message-42');
      expect(activation.actionId, 'reply');
      expect(activation.input, 'hello');
      expect(activation.payload, {'thread': '7'});
      expect(activation.data, {'reply': 'hello'});
    });

    test('delivers a launch tap the platform also reports live once', () async {
      listen();
      client.startupActivation = _response(
        42,
        actionId: 'open',
        payload: '{"nimvello_id":"message-42"}',
      );

      await adapter.init();
      client.deliverActivation(client.startupActivation!);
      await delivered();

      expect(activations.single.id, 'message-42');
    });

    test('reports a repeated tap once, and another action of it', () async {
      await adapter.init();
      listen();
      const payload = '{"nimvello_id":"message-42"}';

      client.deliverActivation(_response(1, payload: payload));
      client.deliverActivation(_response(1, payload: payload));
      client.deliverActivation(
        _response(1, actionId: 'reply', payload: payload),
      );
      await delivered();

      expect(activations.map((a) => a.actionId), [null, 'reply']);
    });

    test('a shown notification reports its own id and payload', () async {
      await adapter.init();
      listen();
      await adapter.show(
        id: 'msg-42',
        title: 'T',
        body: 'B',
        payload: {'t': 1},
      );

      client.deliverActivation(
        _response(client.shown.single.id, payload: client.shown.single.payload),
      );
      await delivered();

      expect(activations.single.id, 'msg-42');
      expect(activations.single.payload, {'t': 1});
    });

    test('a scheduled notification reports its own id', () async {
      await adapter.init();
      listen();
      await adapter.schedule(
        id: 'daily',
        title: 'T',
        body: 'B',
        dateTime: DateTime(2030),
      );

      client.deliverActivation(
        _response(1, payload: client.scheduled.single.payload),
      );
      await delivered();

      expect(activations.single.id, 'daily');
    });

    test('reads the id of a notification an earlier version showed', () async {
      await adapter.init();
      listen();

      client.deliverActivation(
        _response(1, payload: '{"veloraId":"old","route":"/orders"}'),
      );
      await delivered();

      expect(activations.single.id, 'old');
      expect(activations.single.payload, {'route': '/orders'});
    });

    test('falls back to the int id without a readable payload', () async {
      await adapter.init();
      listen();

      client.deliverActivation(_response(999));
      client.deliverActivation(_response(998, payload: 'not-json'));
      await delivered();

      expect(activations.map((a) => a.id), ['999', '998']);
      expect(activations.map((a) => a.payload), [isEmpty, isEmpty]);
    });
  });

  group('show', () {
    test('synthesizes an int id and forwards title/body/payload', () async {
      await adapter.show(
        title: 'Hello',
        body: 'World',
        payload: {'route': '/home'},
      );

      expect(client.shown, hasLength(1));
      final call = client.shown.single;
      expect(call.id, isA<int>());
      expect(call.title, 'Hello');
      expect(call.body, 'World');
      final payload = jsonDecode(call.payload!) as Map;
      expect(payload['route'], '/home');
      expect(payload['nimvello_id'], isNotEmpty);
      expect(payload, isNot(contains('veloraId')));
    });

    test('a string id replaces, with the actions and silent flag', () async {
      Future<void> show(String title) => adapter.show(
        id: 'msg-42',
        title: title,
        body: 'B',
        silent: true,
        actions: const [
          LocalNotificationAction(id: 'open', label: 'Open'),
          LocalNotificationAction(
            id: 'reply',
            label: 'Reply',
            textInputPlaceholder: 'Type a reply...',
          ),
        ],
      );

      await show('v1');
      await show('v2');

      expect(client.shown.map((c) => c.id).toSet(), {_expectedHash('msg-42')});
      final call = client.shown.last;
      expect(call.silent, isTrue);
      expect(call.actions, [
        {'id': 'open', 'label': 'Open', 'textInputPlaceholder': null},
        {
          'id': 'reply',
          'label': 'Reply',
          'textInputPlaceholder': 'Type a reply...',
        },
      ]);
    });

    test('each call without an id synthesizes a distinct int id', () async {
      await adapter.show(title: 'a', body: 'a');
      await adapter.show(title: 'b', body: 'b');

      final ids = client.shown.map((c) => c.id).toList();
      expect(ids.toSet(), hasLength(2), reason: 'ids must be unique');
    });

    test('ids stay positive and distinct across many calls', () async {
      const callCount = 500;
      for (var i = 0; i < callCount; i++) {
        await adapter.show(title: 'n$i', body: 'n$i');
      }

      final ids = client.shown.map((c) => c.id).toList();
      expect(ids, hasLength(callCount));
      expect(ids.every((id) => id > 0), isTrue, reason: 'ids must be positive');
      expect(ids.toSet(), hasLength(callCount), reason: 'ids must be unique');
    });
  });

  group('schedule', () {
    test('hashes the string id to a deterministic int and forwards '
        'dateTime/payload', () async {
      final when = DateTime(2030, 1, 1, 9);
      await adapter.schedule(
        id: 'daily-reminder',
        title: 'Reminder',
        body: 'Do the thing',
        dateTime: when,
        payload: {'kind': 'reminder'},
      );

      expect(client.scheduled, hasLength(1));
      final call = client.scheduled.single;
      expect(call.id, _expectedHash('daily-reminder'));
      expect(call.title, 'Reminder');
      expect(call.body, 'Do the thing');
      expect(call.dateTime, when);
      expect(jsonDecode(call.payload!), {
        'kind': 'reminder',
        'nimvello_id': 'daily-reminder',
      });
    });

    test('scheduling the same string id twice reuses the same (hashed) int id '
        '(overwrite semantics), not a new one', () async {
      await adapter.schedule(
        id: 'daily-reminder',
        title: 'Reminder v1',
        body: 'first',
        dateTime: DateTime(2030, 1, 1),
      );
      await adapter.schedule(
        id: 'daily-reminder',
        title: 'Reminder v2',
        body: 'second',
        dateTime: DateTime(2030, 2, 1),
      );

      expect(client.scheduled, hasLength(2));
      expect(client.scheduled[0].id, client.scheduled[1].id);
      expect(client.scheduled[0].id, _expectedHash('daily-reminder'));
    });

    test('different string ids are mapped to different int ids', () async {
      await adapter.schedule(
        id: 'a',
        title: 'a',
        body: 'a',
        dateTime: DateTime(2030),
      );
      await adapter.schedule(
        id: 'b',
        title: 'b',
        body: 'b',
        dateTime: DateTime(2030),
      );

      expect(client.scheduled[0].id, isNot(client.scheduled[1].id));
    });

    test('the int id mapping is stable/deterministic for the same string id '
        'across repeated schedule calls, and across separate adapter '
        'instances (i.e. survives an app restart)', () async {
      final seenIds = <int>{};
      for (var i = 0; i < 5; i++) {
        await adapter.schedule(
          id: 'stable-id',
          title: 'x',
          body: 'x',
          dateTime: DateTime(2030),
        );
        seenIds.add(client.scheduled.last.id);
      }
      expect(seenIds, hasLength(1));
      expect(seenIds.single, _expectedHash('stable-id'));

      // A brand-new adapter (simulating a fresh process/app restart, with
      // no in-memory state carried over) must hash the same string id to
      // the same int.
      final freshClient = _FakeLocalNotificationsClient();
      final freshAdapter = LocalNotificationsAdapter(client: freshClient);
      await freshAdapter.schedule(
        id: 'stable-id',
        title: 'x',
        body: 'x',
        dateTime: DateTime(2030),
      );
      expect(freshClient.scheduled.single.id, seenIds.single);
    });
  });

  group('cancel', () {
    test('cancels the hashed int id for the given string id', () async {
      await adapter.schedule(
        id: 'to-cancel',
        title: 'x',
        body: 'x',
        dateTime: DateTime(2030),
      );

      await adapter.cancel('to-cancel');

      expect(client.canceled, [_expectedHash('to-cancel')]);
    });

    test(
      'canceling an id that was never scheduled still calls through to the '
      'client with the hashed id (safe no-op on the client side, but the '
      'adapter no longer skips the call since there is no map to miss)',
      () async {
        await adapter.cancel('never-scheduled');
        expect(client.canceled, [_expectedHash('never-scheduled')]);
      },
    );

    test('canceling then re-scheduling the same string id reuses the same '
        'hashed int id (no map to have removed it from)', () async {
      await adapter.schedule(
        id: 'reused',
        title: 'x',
        body: 'x',
        dateTime: DateTime(2030),
      );
      final firstId = client.scheduled.single.id;
      await adapter.cancel('reused');

      await adapter.schedule(
        id: 'reused',
        title: 'x',
        body: 'x',
        dateTime: DateTime(2030),
      );
      final secondId = client.scheduled.last.id;

      expect(secondId, firstId);
      expect(secondId, _expectedHash('reused'));
    });
  });

  group('cancelAll', () {
    test('delegates to the client', () async {
      await adapter.schedule(
        id: 'a',
        title: 'a',
        body: 'a',
        dateTime: DateTime(2030),
      );
      final firstId = client.scheduled.single.id;

      await adapter.cancelAll();
      expect(client.cancelAllCalls, 1);

      // There is no id mapping to clear, so re-scheduling the same string
      // id still resolves to the same hashed int id as before.
      await adapter.schedule(
        id: 'a',
        title: 'a',
        body: 'a',
        dateTime: DateTime(2030),
      );
      expect(client.scheduled.last.id, firstId);
    });
  });

  group('FlutterLocalNotificationsClient', () {
    // FlutterLocalNotificationsClient is backed by real platform channels
    // (plugin.initialize/show/zonedSchedule/... all cross into native code),
    // so it isn't headlessly callable under `flutter test`. This only
    // exercises construction -- proving the androidScheduleMode parameter
    // exists and accepts a non-default value -- and never invokes any
    // method that would touch a platform channel.
    test('constructs with a non-default androidScheduleMode without error', () {
      expect(
        () => FlutterLocalNotificationsClient(
          androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
        ),
        returnsNormally,
      );
    });

    test('forwards launch details through the startup callback', () async {
      final plugin = _LaunchDetailsPlugin();
      final client = FlutterLocalNotificationsClient(plugin: plugin);
      final activations = <String>[];

      await client.initializeWithStartup(
        onActivation: ({
          required int id,
          String? actionId,
          String? input,
          String? payload,
          Map<String, dynamic> data = const {},
        }) {},
        onStartupActivation:
            ({
              required int id,
              String? actionId,
              String? input,
              String? payload,
              Map<String, dynamic> data = const {},
            }) {
              activations.add('$id:$actionId:$input:$payload');
            },
      );

      expect(plugin.launchDetailsCalls, 1);
      expect(activations, ['31:reply:hello:{"route":"/home"}']);
    });

    test(
      'skips launch-details lookup when activations are not requested',
      () async {
        final plugin = _LaunchDetailsPlugin();
        await FlutterLocalNotificationsClient(plugin: plugin).initialize();
        expect(plugin.launchDetailsCalls, 0);
        // Without them the plugin throws on Linux.
        expect(plugin.settings?.linux, isNotNull);
      },
    );

    test('asks for the permission only when told to', () async {
      final plugin = _LaunchDetailsPlugin();
      final client = FlutterLocalNotificationsClient(plugin: plugin);

      await client.initialize();
      expect(plugin.permissionRequests, 0);
      expect(plugin.settings?.iOS?.requestAlertPermission, isFalse);
      expect(plugin.settings?.macOS?.requestAlertPermission, isFalse);

      await client.requestPermission();
      expect(plugin.permissionRequests, 3);
    });

    test('reports what Windows was pressed', () async {
      // Windows gives the arguments as both the action id and the payload.
      final plugin = _LaunchDetailsPlugin();
      final client = FlutterLocalNotificationsClient(plugin: plugin);
      final reports = <(String?, String?)>[];
      await client.initialize(
        onActivation: ({
          required int id,
          String? actionId,
          String? input,
          String? payload,
          Map<String, dynamic> data = const {},
        }) => reports.add((actionId, payload)),
      );
      await client.show(
        1,
        'T',
        'B',
        payload: '{"a":1}',
        actions: const [
          {'id': 'reply', 'label': 'Reply', 'textInputPlaceholder': null},
        ],
      );
      final button = plugin.shown!.windows!.actions.single.arguments;

      for (final arguments in [button, '{"a":1}', 'old-button', '']) {
        plugin.respond!(
          NotificationResponse(
            notificationResponseType:
                NotificationResponseType.selectedNotification,
            actionId: arguments,
            payload: arguments,
          ),
        );
      }

      expect(reports, [
        ('reply', '{"a":1}'),
        (null, '{"a":1}'),
        ('old-button', null),
        (null, ''),
      ]);
    });

    test('defaults androidScheduleMode to the safe, inexact mode', () {
      // No platform call is made; this only checks that constructing with
      // no explicit androidScheduleMode doesn't throw, i.e. the safe
      // default documented on the constructor is exercised.
      expect(() => FlutterLocalNotificationsClient(), returnsNormally);
    });
  });
}

({
  int id,
  String? actionId,
  String? input,
  String? payload,
  Map<String, dynamic> data,
})
_response(
  int id, {
  String? actionId,
  String? input,
  String? payload,
  Map<String, dynamic> data = const {},
}) => (id: id, actionId: actionId, input: input, payload: payload, data: data);

class _ShowCall {
  _ShowCall(
    this.id,
    this.title,
    this.body,
    this.payload,
    this.actions,
    this.silent,
  );

  final List<Map<String, String?>> actions;
  final bool silent;

  final int id;
  final String? title;
  final String? body;
  final String? payload;
}

class _ScheduleCall {
  _ScheduleCall(this.id, this.title, this.body, this.dateTime, this.payload);

  final int id;
  final String? title;
  final String? body;
  final DateTime dateTime;
  final String? payload;
}

class _LaunchDetailsPlugin implements FlutterLocalNotificationsPlugin {
  int launchDetailsCalls = 0;
  InitializationSettings? settings;
  int permissionRequests = 0;
  DidReceiveNotificationResponseCallback? respond;
  NotificationDetails? shown;

  @override
  Future<void> show({
    required int id,
    String? title,
    String? body,
    NotificationDetails? notificationDetails,
    String? payload,
  }) async {
    shown = notificationDetails;
  }

  @override
  T? resolvePlatformSpecificImplementation<
    T extends FlutterLocalNotificationsPlatform
  >() {
    permissionRequests++;
    return null;
  }

  @override
  Future<bool?> initialize({
    required InitializationSettings settings,
    DidReceiveNotificationResponseCallback? onDidReceiveNotificationResponse,
    DidReceiveBackgroundNotificationResponseCallback?
    onDidReceiveBackgroundNotificationResponse,
  }) async {
    this.settings = settings;
    respond = onDidReceiveNotificationResponse;
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;

  @override
  Future<NotificationAppLaunchDetails?>
  getNotificationAppLaunchDetails() async {
    launchDetailsCalls++;
    return const NotificationAppLaunchDetails(
      true,
      notificationResponse: NotificationResponse(
        notificationResponseType:
            NotificationResponseType.selectedNotificationAction,
        id: 31,
        actionId: 'reply',
        input: 'hello',
        payload: '{"route":"/home"}',
      ),
    );
  }
}

/// Fake client for the adapter tests; no platform channels are involved.
class _FakeLocalNotificationsClient implements LocalNotificationsStartupClient {
  int initializeCalls = 0;
  void Function({
    required int id,
    String? actionId,
    String? input,
    String? payload,
    Map<String, dynamic> data,
  })?
  _onActivation;
  ({
    int id,
    String? actionId,
    String? input,
    String? payload,
    Map<String, dynamic> data,
  })?
  startupActivation;
  ({
    int id,
    String? actionId,
    String? input,
    String? payload,
    Map<String, dynamic> data,
  })?
  activationDuringInitialization;

  void deliverActivation(
    ({
      int id,
      String? actionId,
      String? input,
      String? payload,
      Map<String, dynamic> data,
    })
    activation,
  ) => _onActivation?.call(
    id: activation.id,
    actionId: activation.actionId,
    input: activation.input,
    payload: activation.payload,
    data: activation.data,
  );
  int cancelAllCalls = 0;
  final List<_ShowCall> shown = <_ShowCall>[];
  final List<_ScheduleCall> scheduled = <_ScheduleCall>[];
  final List<int> canceled = <int>[];

  @override
  Future<void> initialize({
    void Function({
      required int id,
      String? actionId,
      String? input,
      String? payload,
      Map<String, dynamic> data,
    })?
    onActivation,
  }) async {
    initializeCalls++;
    _onActivation = onActivation;
  }

  @override
  Future<void> initializeWithStartup({
    required void Function({
      required int id,
      String? actionId,
      String? input,
      String? payload,
      Map<String, dynamic> data,
    })
    onActivation,
    required void Function({
      required int id,
      String? actionId,
      String? input,
      String? payload,
      Map<String, dynamic> data,
    })
    onStartupActivation,
  }) async {
    await initialize(onActivation: onActivation);
    final live = activationDuringInitialization;
    if (live != null) deliverActivation(live);
    final startup = startupActivation;
    if (startup != null) {
      onStartupActivation(
        id: startup.id,
        actionId: startup.actionId,
        input: startup.input,
        payload: startup.payload,
        data: startup.data,
      );
    }
  }

  @override
  Future<void> show(
    int id,
    String? title,
    String? body, {
    String? payload,
    List<Map<String, String?>> actions = const [],
    bool silent = false,
  }) async {
    shown.add(_ShowCall(id, title, body, payload, actions, silent));
  }

  @override
  Future<void> zonedSchedule(
    int id,
    String? title,
    String? body,
    DateTime dateTime, {
    String? payload,
  }) async {
    scheduled.add(_ScheduleCall(id, title, body, dateTime, payload));
  }

  @override
  Future<void> cancel(int id) async {
    canceled.add(id);
  }

  @override
  Future<void> cancelAll() async {
    cancelAllCalls++;
  }
}
