import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello/nimvello.dart';

// No test here may initialize a binding itself.
void main() {
  test('testBoot needs no binding from the test', () async {
    await Nimvello.testBoot();

    // Locales are picked from the device's, which only a binding knows.
    expect(() => WidgetsBinding.instance, returnsNormally);
    await Nimvello.reset();
  });
}
