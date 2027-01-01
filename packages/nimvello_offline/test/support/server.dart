import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:nimvello_db/nimvello_db.dart';

class CreateTodos extends DbMigration {
  @override
  int get version => 1;

  @override
  Future<void> up(DbMigrationContext context) =>
      context.execute('CREATE TABLE todos (id TEXT PRIMARY KEY, title TEXT)');
}

final schema = DbSchema.fromMigrations(
  migrations: [CreateTodos()],
  clearOnLogout: ['todos'],
);

/// Answers each request with [answer]: a status code, a JSON body, or `null`
/// for a server that can't be reached. It signs in `{'id': n}` with the token
/// `token-n`, and refuses the tokens in [expired].
class Server implements HttpClientAdapter {
  final sent = <RequestOptions>[];
  final expired = <String>{};
  bool reachable = true;
  FutureOr<Object?> Function(RequestOptions options) answer = (_) =>
      <String, Object?>{};

  /// The requests that weren't for signing in or out.
  List<RequestOptions> get writes => [
    for (final options in sent)
      if (!options.path.startsWith('/auth/')) options,
  ];

  List<String> get lines => [
    for (final options in writes) '${options.method} ${options.path}',
  ];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (!reachable) {
      throw DioException.connectionError(
        requestOptions: options,
        reason: 'offline',
      );
    }
    sent.add(options);
    final Object? value;
    if (options.path == '/auth/login') {
      final id = (options.data as Map)['id'];
      value = {
        'token': 'token-$id',
        'user': {'id': id, 'name': 'User'},
      };
    } else if (expired.any(
      (token) => options.headers['Authorization'] == 'Bearer $token',
    )) {
      value = 401;
    } else {
      value = await answer(options);
    }
    if (value == null) {
      throw DioException.connectionError(
        requestOptions: options,
        reason: 'offline',
      );
    }
    return ResponseBody.fromString(
      jsonEncode(value is int ? {'message': 'No.'} : value),
      value is int ? value : 200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
