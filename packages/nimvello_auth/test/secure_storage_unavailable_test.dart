import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello_auth/nimvello_auth.dart';
import 'package:nimvello_http/nimvello_http.dart';
import 'package:nimvello_storage/nimvello_storage.dart';
import 'package:nimvello_storage/testing.dart';

const _ada = {'id': 7, 'name': 'Ada'};

void main() {
  late FakeStorage storage;
  late _Keyring keyring;
  late _Server server;

  setUp(() async {
    storage = FakeStorage();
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

  test('a sign-in over a restored session touches nothing', () async {
    await storeSession();
    final auth = await boot();
    keyring.locked = true;

    await expectLater(
      auth.login({'email': 'bob@example.test'}),
      throwsA(isA<AlreadySignedInException>()),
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

  test('a stored user that is no JSON object boots signed out', () async {
    await storage.set('velora.auth.user', '{broken');
    keyring.token = 'stored';

    final auth = await boot();

    expect(auth.check, isFalse);
    expect(auth.hasStoredUser, isFalse);
    expect(auth.storedUserId, isNull);
    // A token without a user is deleted.
    expect(keyring.token, isNull);
  });

  test('a logout deletes the token when a preference stays', () async {
    await storeSession();
    final auth = await boot();
    storage.failure = 'disk full';

    await expectLater(auth.logout(), throwsA(isA<StorageException>()));

    expect(auth.check, isFalse);
    expect(keyring.token, isNull);
  });
}

class _Keyring implements TokenStore {
  String? token;
  bool locked = false;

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
