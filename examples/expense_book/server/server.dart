// The API that Expense Book talks to. Keeps everything in memory.
//
//   dart server/server.dart
//
// Sign in with ada@example.com or grace@example.com and `password`.
import 'dart:convert';
import 'dart:io';
import 'dart:math';

const _users = [
  {'id': 1, 'name': 'Ada Lovelace', 'email': 'ada@example.com'},
  {'id': 2, 'name': 'Grace Hopper', 'email': 'grace@example.com'},
];
const _password = 'password';

/// The user id by token.
final _tokens = <String, int>{};

/// The expenses by user id, then by their own id.
final _expenses = <int, Map<String, Map<String, Object?>>>{};

Future<void> main(List<String> arguments) async {
  final port = int.parse(Platform.environment['PORT'] ?? '8000');
  final server = await HttpServer.bind(InternetAddress.anyIPv4, port);
  stdout.writeln('Expense Book API on port $port');
  for (final network in await NetworkInterface.list(
    type: InternetAddressType.IPv4,
  )) {
    for (final address in network.addresses) {
      stdout.writeln('  http://${address.address}:$port/api');
    }
  }
  await for (final request in server) {
    try {
      await _answer(request);
    } catch (error) {
      stderr.writeln('${request.method} ${request.uri.path}: $error');
      await _json(request, 400, {'message': 'Bad request.'});
    }
  }
}

Future<void> _answer(HttpRequest request) async {
  request.response.headers
    ..set('Access-Control-Allow-Origin', '*')
    ..set('Access-Control-Allow-Methods', 'GET, POST, PUT, DELETE, OPTIONS')
    ..set(
      'Access-Control-Allow-Headers',
      'Authorization, Accept, Content-Type',
    );
  if (request.method == 'OPTIONS') return _json(request, 204, null);

  final text = await utf8.decodeStream(request);
  final body = text.isEmpty
      ? const <String, Object?>{}
      : jsonDecode(text) as Map<String, Object?>;
  final path = request.uri.path.replaceFirst(RegExp('^/api'), '');
  if (path == '/auth/login') return _login(request, body);

  final token = request.headers
      .value('authorization')
      ?.replaceFirst('Bearer ', '');
  final userId = _tokens[token];
  if (userId == null) {
    return _json(request, 401, {'message': 'Unauthenticated.'});
  }

  final expenses = _expenses.putIfAbsent(userId, () => {});
  switch ((request.method, path.split('/').skip(1).toList())) {
    case ('GET', ['auth', 'me']):
      return _json(request, 200, {'user': _user(userId)});
    case ('POST', ['auth', 'logout']):
      _tokens.remove(token);
      return _json(request, 204, null);
    case ('POST', ['auth', 'logout-everywhere']):
      _tokens.removeWhere((_, id) => id == userId);
      return _json(request, 204, null);
    case ('GET', ['expenses']):
      return _json(request, 200, {'data': expenses.values.toList()});
    case ('POST', ['expenses']):
      final id = '${body['id'] ?? _randomText()}';
      return _save(request, expenses, id, body, 201);
    case ('GET', ['expenses', final id]) when expenses.containsKey(id):
      return _json(request, 200, {'data': expenses[id]});
    case ('PUT', ['expenses', final id]) when expenses.containsKey(id):
      return _save(request, expenses, id, body, 200);
    case ('DELETE', ['expenses', final id]):
      expenses.remove(id);
      return _json(request, 204, null);
    default:
      return _json(request, 404, {'message': 'Not found.'});
  }
}

Future<void> _login(HttpRequest request, Map<String, Object?> body) {
  final user = _users.where((user) => user['email'] == body['email']);
  if (user.isEmpty || body['password'] != _password) {
    const message = 'These credentials do not match our records.';
    return _json(request, 422, {
      'message': message,
      'errors': {
        'email': [message],
      },
    });
  }
  final token = _randomText();
  _tokens[token] = user.first['id']! as int;
  return _json(request, 200, {'token': token, 'user': user.first});
}

Future<void> _save(
  HttpRequest request,
  Map<String, Map<String, Object?>> expenses,
  String id,
  Map<String, Object?> body,
  int status,
) {
  final name = '${body['name'] ?? ''}'.trim();
  final amount = num.tryParse('${body['amount']}');
  final errors = {
    if (name.isEmpty) 'name': ['The name field is required.'],
    if (amount == null) 'amount': ['The amount field must be a number.'],
  };
  if (errors.isNotEmpty) {
    return _json(request, 422, {
      'message': errors.values.first.first,
      'errors': errors,
    });
  }
  expenses[id] = {
    'id': id,
    'name': name,
    'amount': amount,
    'spent_on': body['spent_on'],
    'updated_at': DateTime.now().toUtc().toIso8601String(),
  };
  return _json(request, status, {'data': expenses[id]});
}

Map<String, Object> _user(int id) =>
    _users.firstWhere((user) => user['id'] == id);

String _randomText() {
  final random = Random.secure();
  return base64Url.encode(List.generate(24, (_) => random.nextInt(256)));
}

Future<void> _json(HttpRequest request, int status, Object? body) async {
  stdout.writeln('${request.method} ${request.uri.path} $status');
  request.response.statusCode = status;
  if (body != null) {
    request.response.headers.contentType = ContentType.json;
    request.response.write(jsonEncode(body));
  }
  await request.response.close();
}
