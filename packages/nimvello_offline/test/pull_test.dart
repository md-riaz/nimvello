import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello/nimvello.dart' hide Response;
import 'package:nimvello_db/nimvello_db.dart';
import 'package:nimvello_offline/nimvello_offline.dart';

/// Answers the first look only when [first] is completed.
class _SlowSource extends ToggleConnectivitySource {
  final first = Completer<bool>();

  @override
  Future<bool> isConnected() => first.future;
}

class _CreateTodos extends DbMigration {
  @override
  int get version => 1;

  @override
  Future<void> up(DbMigrationContext context) =>
      context.execute('CREATE TABLE todos (id TEXT PRIMARY KEY, title TEXT)');
}

typedef _Row = Map<String, dynamic>;

/// Answers every request with [answer], after [requests] has got its line.
class _Server extends ApiInterceptor {
  final requests = <String>[];
  FutureOr<Object?> Function(RequestOptions request) answer = (_) => null;

  @override
  Future<void> onRequest(
    RequestOptions options,
    RequestInterceptorHandler handler,
  ) async {
    requests.add('${options.method} ${options.path}');
    final data = await answer(options);
    final status = data is int ? data : 200;
    final response = Response<Object?>(
      requestOptions: options,
      statusCode: status,
      data: data is int ? {'message': 'No.'} : data,
    );
    if (status < 400) return handler.resolve(response);
    handler.reject(
      DioException.badResponse(
        statusCode: status,
        requestOptions: options,
        response: response,
      ),
      true,
    );
  }
}

void main() {
  late _Server server;
  late ToggleConnectivitySource connection;
  late OfflineFirstRepository<_Row, String> todos;
  final rejected = <String>[];

  Future<List<Object?>> titles() async => [
    for (final row in await todos.index()) row['title'],
  ];

  setUp(() async {
    server = _Server();
    connection = ToggleConnectivitySource();
    rejected.clear();
    await Nimvello.testBoot(
      plugins: [
        NimvelloDbPlugin.inMemory(
          DbSchema.fromMigrations(migrations: [_CreateTodos()]),
        ),
        NimvelloOfflinePlugin(
          source: connection,
          onRejected: (request, error) =>
              rejected.add('${request.path}: ${error.message}'),
        ),
      ],
    );
    Nimvello.api.addInterceptor(server);
    todos = OfflineFirstRepository(
      table: NimvelloDb.table(
        table: 'todos',
        fromMap: (row) => row,
        toMap: (row) => row,
      ),
      endpoint: '/todos',
    );
  });

  tearDown(() async {
    await NimvelloDb.instance.close();
    await Nimvello.reset();
  });

  /// Goes online or offline, and lets the app notice.
  Future<void> setOnline(bool online) async {
    connection.setOnline(online);
    await pumpEventQueue();
  }

  test('makes the table match the server', () async {
    await todos.table.insert({'id': 'old', 'title': 'Gone'});
    await todos.table.insert({'id': 'a', 'title': 'Before'});
    server.answer = (_) => {
      'data': [
        {'id': 'a', 'title': 'After'},
        {'id': 'b', 'title': 'New'},
      ],
    };
    final seen = <int>[];
    final watching = todos.watchAll().listen((rows) => seen.add(rows.length));
    await pumpEventQueue();

    await todos.pull();
    await pumpEventQueue();

    expect(await titles(), unorderedEquals(['After', 'New']));
    expect(seen, [2, 2], reason: 'one change for the watchers');
    await watching.cancel();
  });

  test('does nothing while offline', () async {
    await setOnline(false);
    await todos.pull();
    expect(server.requests, isEmpty);
  });

  test('sends what waits first, and keeps what still waits', () async {
    await setOnline(false);
    await todos.table.insert({'id': 'a', 'title': 'Server'});
    await todos.table.insert({'id': 'b', 'title': 'Server'});
    await todos.store({'id': 'new', 'title': 'Mine'});
    await todos.update('a', {'id': 'a', 'title': 'Mine too'});
    await todos.destroy('b');
    server.answer = (request) => request.method == 'GET'
        ? [
            {'id': 'a', 'title': 'Server'},
            {'id': 'b', 'title': 'Server'},
          ]
        : 500;
    await setOnline(true);

    await todos.pull();
    expect(await titles(), unorderedEquals(['Mine', 'Mine too']));

    // The server works again.
    server.requests.clear();
    server.answer = (request) => request.method == 'GET'
        ? [
            {'id': 'a', 'title': 'Mine too'},
            {'id': 'new', 'title': 'Mine'},
          ]
        : <String, Object?>{};
    await todos.pull();
    expect(server.requests, [
      'POST /todos',
      'PUT /todos/a',
      'DELETE /todos/b',
      'GET /todos',
    ]);
    expect(await titles(), unorderedEquals(['Mine', 'Mine too']));
  });

  test('asks again when a record is made while the server answers', () async {
    final stored = <Object?>[];
    final slow = Completer<void>();
    server.answer = (request) async {
      if (request.method != 'GET') {
        stored.add(request.data);
        return <String, Object?>{};
      }
      final answer = [...stored];
      if (!slow.isCompleted) await slow.future;
      return answer;
    };

    final pull = todos.pull();
    await pumpEventQueue();
    await todos.store({'id': 'a', 'title': 'Meanwhile'});
    await pumpEventQueue();
    slow.complete();
    await pull;

    expect(await titles(), ['Meanwhile']);
  });

  test('says when the server refuses a write', () async {
    await setOnline(false);
    await todos.store({'id': 'a', 'title': 'Refused'});
    server.answer = (request) => request.method == 'GET' ? <Object?>[] : 422;
    await setOnline(true);
    await todos.pull();

    expect(rejected, ['/todos: No.']);
    expect(await titles(), isEmpty);
  });

  test('waits for a flush that is running', () async {
    await setOnline(false);
    await todos.store({'id': 'a', 'title': 'Mine'});
    final slow = Completer<void>();
    server.answer = (request) async {
      if (request.method == 'GET') {
        return [
          {'id': 'a', 'title': 'Mine'},
          {'id': 'b', 'title': 'Other'},
        ];
      }
      await slow.future;
      return <String, Object?>{};
    };
    await setOnline(true);

    final pull = todos.pull();
    await pumpEventQueue();
    expect(server.requests, ['POST /todos']);
    slow.complete();
    await pull;

    expect(await titles(), unorderedEquals(['Mine', 'Other']));
  });

  test('an answer that comes after the logout is not stored', () async {
    Nimvello.actingAs(const AuthUser(id: 1, name: 'Ada'));
    final slow = Completer<void>();
    server.answer = (request) async {
      if (request.method == 'GET')
        return [
          <String, Object?>{'id': 'a'},
        ];
      await slow.future;
      return <String, Object?>{};
    };
    await todos.store({'id': 'mine', 'title': 'Slow'});
    await pumpEventQueue();

    final pull = todos.pull();
    await todos.table.deleteAll();
    Nimvello.auth.state.value = SessionState.loggingOut;
    slow.complete();
    await pull;
    expect(await titles(), isEmpty);

    await todos.pull();
    expect(await titles(), isEmpty);
    expect(server.requests, ['POST /todos']);
  });

  test('an int id has to be given', () async {
    final numbered = OfflineFirstRepository<_Row, int>(
      table: NimvelloDb.table(
        table: 'todos',
        fromMap: (row) => row,
        toMap: (row) => row,
      ),
      endpoint: '/todos',
    );
    await expectLater(
      numbered.store({'title': 'No id'}),
      throwsA(isA<ArgumentError>()),
    );
  });

  test('a pull before the first look waits for it', () async {
    final slow = _SlowSource();
    final repository = OfflineFirstRepository<_Row, String>(
      table: todos.table,
      endpoint: '/todos',
      connectivity: ConnectivityService(slow),
    );
    server.answer = (_) => throw StateError('No network.');

    var done = false;
    final pull = repository.pull().then((_) => done = true);
    await Future<void>.delayed(Duration.zero);
    expect(done, isFalse);
    slow.first.complete(false);
    await pull;

    expect(server.requests, isEmpty);
  });
}
