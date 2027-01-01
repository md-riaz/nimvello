import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello_core/nimvello_core.dart';
import 'package:nimvello_http/nimvello_http.dart';

import 'support/test_session.dart';

/// Fails every request with [type], or answers it with [status].
class _Adapter implements HttpClientAdapter {
  _Adapter({this.type, this.status = 200});

  final DioExceptionType? type;
  final int status;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (type case final type?) {
      throw DioException(requestOptions: options, type: type);
    }
    return ResponseBody.fromString(
      '{"message":"no","errors":{"email":["Taken"]}}',
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

Future<NimvelloFailure> _failureOf(
  HttpClientAdapter adapter, {
  Future<String?> Function()? read,
}) async {
  final client = ApiHttpClient(
    baseUrl: 'https://api.example.com',
    session: read == null ? null : () => TestSession.reading(read),
  );
  client.dio.httpClientAdapter = adapter;
  try {
    await client.post<Object?>('/x');
  } catch (error, stackTrace) {
    final failure = NimvelloFailure.from(error, stackTrace);
    expect(failure.cause, same(error));
    expect(failure.stackTrace, same(stackTrace));
    return failure;
  }
  fail('The request did not fail.');
}

class _Unavailable implements FailureSource {
  @override
  NimvelloFailure toFailure([StackTrace? stackTrace]) =>
      StorageUnavailableFailure(this, stackTrace);
}

void main() {
  test('a connection error is a network failure', () async {
    final failure = await _failureOf(
      _Adapter(type: DioExceptionType.connectionError),
    );

    expect(failure, isA<NetworkFailure>());
  });

  test('every Dio timeout is a timeout failure', () async {
    for (final type in [
      DioExceptionType.connectionTimeout,
      DioExceptionType.sendTimeout,
      DioExceptionType.receiveTimeout,
    ]) {
      final failure = await _failureOf(_Adapter(type: type));

      expect(failure, isA<TimeoutFailure>(), reason: '$type');
      expect((failure.cause as ApiException).isConnectionError, isTrue);
    }
  });

  test('postWithin that runs out of time is a timeout failure', () async {
    final client = ApiHttpClient(baseUrl: 'https://api.example.com');
    client.dio.httpClientAdapter = _Silent();

    await expectLater(
      client.postWithin(const Duration(milliseconds: 10), '/logout'),
      throwsA(
        isA<ApiException>().having(
          NimvelloFailure.from,
          'failure',
          isA<TimeoutFailure>(),
        ),
      ),
    );
  });

  test('error statuses', () async {
    for (final status in [401, 403]) {
      final failure = await _failureOf(_Adapter(status: status));

      expect(
        failure,
        isA<UnauthorizedFailure>().having(
          (f) => f.statusCode,
          'status',
          status,
        ),
      );
    }
    expect(await _failureOf(_Adapter(status: 408)), isA<TimeoutFailure>());
    for (final status in [400, 422]) {
      expect(
        await _failureOf(_Adapter(status: status)),
        isA<ValidationFailure>().having((f) => f.errors, 'errors', {
          'email': ['Taken'],
        }),
      );
    }
    expect(
      await _failureOf(_Adapter(status: 500)),
      isA<ServerFailure>().having((f) => f.statusCode, 'status', 500),
    );
  });

  test('a status without field errors', () {
    expect(
      NimvelloFailure.from(const ApiException(message: 'no', statusCode: 422)),
      isA<ValidationFailure>(),
    );
    expect(
      NimvelloFailure.from(const ApiException(message: 'no', statusCode: 404)),
      isA<ServerFailure>(),
    );
  });

  test('a session that ended is unauthorized', () {
    expect(
      NimvelloFailure.from(
        const ApiException(message: 'cancelled', sessionEnded: true),
      ),
      isA<UnauthorizedFailure>(),
    );
  });

  test('a token that the storage cannot read', () async {
    final failure = await _failureOf(
      _Adapter(),
      read: () async => throw _Unavailable(),
    );

    expect(failure, isA<StorageUnavailableFailure>());
  });

  test('an unreadable answer is unexpected', () {
    for (final error in [
      const ApiException(message: 'unreadable', statusCode: 200),
      ApiException(message: 'unreadable', cause: TimeoutException('parser')),
    ]) {
      expect(NimvelloFailure.from(error), isA<UnexpectedFailure>());
    }
  });
}

/// Never answers.
class _Silent implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) => Completer<ResponseBody>().future;

  @override
  void close({bool force = false}) {}
}
