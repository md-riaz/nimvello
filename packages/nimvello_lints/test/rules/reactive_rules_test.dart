import 'dart:convert';

import 'package:test/test.dart';

import '../get_fixture.dart';

const _source = '''
import 'package:get/get.dart';

class Obx {
  Obx(Object Function() builder);
}

class BuildContext {}

class Builder {
  Builder({required Object Function(BuildContext context) builder});
}

class Button {
  const Button({void Function()? onTap, void Function(BuildContext)? onOpen});
}

class Label {
  const Label(Object? text, [Object? other]);
}

class TestController extends GetxController {
  final count = 0.obs;
  final items = <String>[].obs;
  final String heading = 'h';
  String get summary => 's';
  void save() {}
}

final controller = TestController();

String helper() => 'n:' + controller.count.value.toString();
String staticHelper() => 'static';
String recursive() => recursive();
String get fileGetter => helper();

void debounce() {}

class Listeners {
  void interval() {}
}

void reads() {
  final count = 0.obs;
  Obx(() => Label(helper()));
  Obx(() => Label(fileGetter));
  Obx(() => Label('n:\$count'));
  Obx(() => Label([for (final item in controller.items) item]));
  Obx(() => Label([...controller.items]));
  Obx(() => Label(controller.count + 1));
  Obx(() => Label(controller.count == 1));
  Obx(() => Label(-controller.count));
  Obx(() => Label(count()));
  Obx(() => Label(controller.count()));
  Obx(() => Label(controller.items.length, controller.items));
  Obx(() => Label(controller.items, controller.summary));
}

void noReads() {
  // expect_lint: obx_with_no_reads
  Obx(() => Label(staticHelper()));
  // expect_lint: obx_with_no_reads
  Obx(() => Label(recursive()));
  // expect_lint: obx_with_no_reads
  Obx(() => Label(controller.count == null));
  // expect_lint: obx_with_no_reads
  Obx(() => Button(onTap: controller.save));
}

void missing() {
  // expect_lint: obx_missing_reactive_read
  Obx(() => Label(controller.items));
  // expect_lint: obx_missing_reactive_read
  Obx(() => Label(controller.items, Button(onTap: controller.save)));
  // expect_lint: obx_missing_reactive_read
  Obx(() => Label(controller.items, controller.heading));
}

class Page {
  Object build(BuildContext context) {
    debounce();
    Listeners().interval();
    Button(onTap: () => ever(controller.count, (_) {}));
    Button(onOpen: (context) => ever(controller.count, (_) {}));
    // expect_lint: ever_in_widget_build
    ever(controller.count, (_) {});
    Builder(builder: (context) {
      // expect_lint: ever_in_widget_build
      once(controller.count);
      // expect_lint: ever_in_widget_build
      ever(controller.count, (_) {});
      return Label('');
    });
    return Label('');
  }
}
''';

void main() {
  test('reactive rules follow what GetX subscribes to', () async {
    final diagnostics = await analyzeWithGet(_source);
    final lines = const LineSplitter().convert(_source);
    for (final code in [
      'obx_with_no_reads',
      'obx_missing_reactive_read',
      'ever_in_widget_build',
    ]) {
      final expected = [
        for (final (index, line) in lines.indexed)
          if (line.contains('// expect_lint: $code')) index + 2,
      ];
      final actual = [
        for (final d in diagnostics)
          if (d.code == code) d.line,
      ]..sort();
      // An `Obx` without reads can also pass an Rx on.
      if (code == 'obx_with_no_reads') {
        expect(actual, containsAll(expected), reason: code);
        final missing = [
          for (final (index, line) in lines.indexed)
            if (line.contains('// expect_lint: obx_missing_reactive_read'))
              index + 2,
        ];
        expect(actual.toSet().difference({...expected, ...missing}), isEmpty);
      } else {
        expect(actual, expected, reason: code);
      }
    }
  }, timeout: const Timeout(Duration(minutes: 3)));
}
