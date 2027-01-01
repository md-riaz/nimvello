import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello_core/nimvello_core.dart';

class _Offline implements FailureSource {
  const _Offline();

  @override
  NimvelloFailure toFailure([StackTrace? stackTrace]) =>
      NetworkFailure(this, stackTrace);
}

void main() {
  test('keeps the cause and the stack trace', () {
    final stack = StackTrace.current;
    final error = StateError('bug');

    final failure = NimvelloFailure.from(error, stack);

    expect(failure, isA<UnexpectedFailure>());
    expect(failure.cause, same(error));
    expect(failure.stackTrace, same(stack));
  });

  test('asks a FailureSource', () {
    final stack = StackTrace.current;

    final failure = NimvelloFailure.from(const _Offline(), stack);

    expect(failure, isA<NetworkFailure>());
    expect(failure.cause, isA<_Offline>());
    expect(failure.stackTrace, same(stack));
  });

  test('maps a TimeoutException', () {
    expect(
      NimvelloFailure.from(TimeoutException('slow')),
      isA<TimeoutFailure>(),
    );
  });

  test('leaves a failure as it is', () {
    const failure = ServerFailure('cause', null, 500);

    expect(NimvelloFailure.from(failure), same(failure));
  });

  test('is a closed set', () {
    // Does not compile when a case is added and not handled.
    String name(NimvelloFailure failure) => switch (failure) {
      NetworkFailure() => 'network',
      TimeoutFailure() => 'timeout',
      UnauthorizedFailure() => 'unauthorized',
      ValidationFailure() => 'validation',
      ServerFailure() => 'server',
      StorageUnavailableFailure() => 'storage',
      UnexpectedFailure() => 'unexpected',
    };

    expect(name(const NetworkFailure('x')), 'network');
  });
}
