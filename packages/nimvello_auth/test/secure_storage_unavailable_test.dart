import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello_auth/nimvello_auth.dart';
import 'package:nimvello_http/nimvello_http.dart';
import 'package:nimvello_storage/nimvello_storage.dart';

const _ada = {'id': 7, 'name': 'Ada'};

void main() {
  late _Storage storage;
  late _Keyring keyring;
  late _Server server;

  setUp(() async {
    storage = _Storage();
    await storage.init();
    keyring = _Keyring();
    server = _Server();
  });

  Future<AuthService> boot() {
    final api = ApiHttpClient(baseUrl: 'https://example.test');
    api.dio.httpClientAdapter = server;
    return AuthService(
      api: api,
      storage: storage,
      tokenStore: keyring,
      config: const AuthConfig(),
    ).init();
  }

  Future<void> storeSession() async {
    await storage.setJson('velora.auth.user', _ada);
    keyring.token = 'stored';
  }

  test('an unreadable store starts signed out and keeps everything', () async {
    await storeSession();
    keyring.locked = true;

    final auth = await boot();

    expect(auth.check, isFalse);
    expect(
      auth.secureStorageError.value?.operation,
      SecureStorageOperation.read,
    );
    expect(keyring.token, 'stored');
    expect(storage.getJson('velora.auth.user'), _ada);

    keyring.locked = false;
    // The token belongs to nobody in this run of the app.
    expect(await auth.token(), isNull);

    final next = await boot();
    expect(next.check, isTrue);
    expect(await next.token(), 'stored');
    expect(next.secureStorageError.value, isNull);
  });

  test('a sign-in that cannot be stored is refused and revoked', () async {
    await storeSession();
    keyring.locked = true;
    final auth = await boot();

    await expectLater(
      auth.login({'email': 'bob@example.test'}),
      throwsA(isA<SecureStorageException>()),
    );

    expect(auth.check, isFalse);
    // Ada's token would be deleted first, and the locked store refuses.
    expect(
      auth.secureStorageError.value?.operation,
      SecureStorageOperation.delete,
    );
    expect(server.revoked, ['Bearer new']);
    expect(keyring.token, 'stored');
    expect(storage.getJson('velora.auth.user'), _ada);
  });

  test('a refused sign-in keeps the session that was there', () async {
    await storeSession();
    final auth = await boot();
    keyring.locked = true;

    await expectLater(
      auth.login({'email': 'bob@example.test'}),
      throwsA(isA<SecureStorageException>()),
    );

    expect(auth.check, isTrue);
    expect(auth.user?.id, 7);
    expect(keyring.token, 'stored');
    expect(storage.getJson('velora.auth.user'), _ada);
  });

  test('a sign-in that can be stored ends the unavailability', () async {
    keyring.locked = true;
    final auth = await boot();
    keyring.locked = false;

    await auth.login({'email': 'bob@example.test'});

    expect(auth.check, isTrue);
    expect(auth.secureStorageError.value, isNull);
    expect(await auth.token(), 'new');
  });

  test('a logout during a sign-in that loses the token is no expiry', () async {
    await storeSession();
    final auth = await boot();
    Future<void>? logout;
    keyring
      ..failingWrites = 2
      ..onFailingWrite = () => logout ??= auth.logout();

    await expectLater(
      auth.login({'email': 'bob@example.test'}),
      throwsA(isA<AuthCancelledException>()),
    );
    await logout;

    expect(auth.check, isFalse);
    expect(auth.sessionExpired, isFalse);
  });

  test('a failed switch never stores the refused token again', () async {
    await storeSession();
    final written = <String>[];
    keyring.written = written;
    storage.failUserWrite = true;
    final auth = await boot();
    // The token of the new user is written, then putting Ada's back fails once.
    keyring.failAfter = 1;

    await expectLater(
      auth.login({'email': 'bob@example.test'}),
      throwsA(anything),
    );

    expect(written.where((token) => token == 'new'), hasLength(1));
    expect(keyring.token, isNot('new'));
  });

  test('a logout revokes the session although the store is locked', () async {
    await storeSession();
    final auth = await boot();
    keyring.locked = true;

    await expectLater(auth.logout(), throwsA(isA<SecureStorageException>()));

    expect(auth.check, isFalse);
    expect(server.revoked, ['Bearer stored']);
    expect(
      auth.secureStorageError.value?.operation,
      SecureStorageOperation.delete,
    );
    keyring.locked = false;
    expect(await auth.token(), isNull, reason: 'it was to be deleted');
    expect((await boot()).check, isFalse);
    expect(keyring.token, isNull);
  });
}

class _Storage extends InMemoryStorage {
  bool failUserWrite = false;

  @override
  Future<void> setJson(String key, Object? value) async {
    if (failUserWrite && value is Map && value['name'] == 'Bob') {
      throw StateError('disk full');
    }
    await super.setJson(key, value);
  }
}

class _Keyring implements TokenStore {
  String? token;
  bool locked = false;

  List<String>? written;

  /// The write after this many fails once.
  int? failAfter;

  /// How many writes delete the token and then fail, as on Darwin.
  int failingWrites = 0;
  void Function()? onFailingWrite;

  void _open(SecureStorageOperation operation) {
    if (locked) throw SecureStorageException(operation, 'locked');
  }

  @override
  Future<String?> getToken() async {
    _open(SecureStorageOperation.read);
    return token;
  }

  @override
  Future<void> setToken(String value) async {
    _open(SecureStorageOperation.write);
    if (failingWrites > 0) {
      failingWrites--;
      token = null;
      onFailingWrite?.call();
      throw const SecureStorageException(SecureStorageOperation.write, 'add');
    }
    if (failAfter == 0) {
      failAfter = null;
      token = null;
      throw const SecureStorageException(SecureStorageOperation.write, 'add');
    }
    if (failAfter != null) failAfter = failAfter! - 1;
    written?.add(value);
    token = value;
  }

  @override
  Future<void> clearToken() async {
    _open(SecureStorageOperation.delete);
    token = null;
  }
}

class _Server implements HttpClientAdapter {
  final List<Object?> revoked = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final login = options.path == const AuthConfig().loginEndpoint;
    if (!login) revoked.add(options.headers['Authorization']);
    return ResponseBody.fromString(
      login ? '{"token":"new","user":{"id":8,"name":"Bob"}}' : '{}',
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
