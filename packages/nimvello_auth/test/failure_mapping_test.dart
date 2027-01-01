import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello_auth/nimvello_auth.dart';
import 'package:nimvello_core/nimvello_core.dart';

void main() {
  test('a session that ended during the sign-in is unauthorized', () {
    expect(
      NimvelloFailure.from(const AuthSessionEndedException(AuthEnd.rejected)),
      isA<UnauthorizedFailure>(),
    );
  });
}
