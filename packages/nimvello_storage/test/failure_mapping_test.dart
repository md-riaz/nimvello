import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello_core/nimvello_core.dart';
import 'package:nimvello_storage/nimvello_storage.dart';

void main() {
  test('storage that cannot be used is unavailable', () {
    for (final error in <Object>[
      const SecureStorageException(SecureStorageOperation.read, 'locked'),
      const StorageException('key', 'The platform refused the change'),
    ]) {
      final failure = NimvelloFailure.from(error);

      expect(failure, isA<StorageUnavailableFailure>());
      expect(failure.cause, same(error));
    }
  });

  test('a value that is not what was asked for is unexpected', () {
    expect(
      NimvelloFailure.from(
        const StorageException('key', FormatException('Not a JSON object')),
      ),
      isA<UnexpectedFailure>(),
    );
  });
}
