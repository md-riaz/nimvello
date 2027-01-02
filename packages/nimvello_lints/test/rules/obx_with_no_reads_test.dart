import 'dart:convert';

import 'package:test/test.dart';

import '../get_fixture.dart';

void main() {
  test('detects only synchronous Obx reactive reads', () async {
    const source = '''
import 'package:get/get.dart';
import 'package:nimvello/nimvello.dart';

class Obx {
  Obx(Object Function() builder);
}

class Text {
  const Text(String text);
}

class SizedBox {
  const SizedBox.shrink();
}

class GestureDetector {
  const GestureDetector({void Function()? onTap, Object? child});
}

class TestController extends GetxController {
  final count = 0.obs;
  final items = <String>[].obs;
  RxInt get rxCount => count;
  bool get isPositive => count.value > 0;
  bool hasItems() => items.isNotEmpty;
}

final controller = TestController();
final GetListenable<int> supertypeCount = 0.obs;

void examples() {
  Obx(() => Text('r:\${controller.isPositive}'));
  Obx(() => Text('r:\${controller.hasItems()}'));

  // expect_lint: obx_with_no_reads
  Obx(() => const Text('Static'));

  // expect_lint: obx_with_no_reads
  Obx(() {
    final value = controller.rxCount;
    return ItemList([], value);
  });

  Obx(() {
    if (controller.items.isEmpty) return const SizedBox.shrink();
    return Text('r:\${controller.items}');
  });

  // expect_lint: obx_with_no_reads
  Obx(() => GestureDetector(
        onTap: () => controller.count.value++,
        child: const Text('tap'),
      ));

  Obx(() => Text('r:\${supertypeCount.value}'));

  Obx(() => Text('r:\${permission.can('users.view')}'));

  Obx(() => Text('r:\${theme.mode}'));
}

late final PermissionService permission;
late final NimvelloTheme theme;

class ItemList {
  ItemList(List<String> items, [Object? other]);
}

class Page {
  int build() {
    ever();
    // expect_lint: obx_with_no_reads
    Obx(() => ItemList(controller.items));
    return controller.count.value;
  }
}
''';

    final diagnostics = await analyzeWithGet(source);
    final errors = diagnostics.where(
      (diagnostic) => diagnostic.code == 'obx_with_no_reads',
    );
    final lines = const LineSplitter().convert(source);
    final expectedLines = [
      for (final (index, line) in lines.indexed)
        if (line.contains('// expect_lint: obx_with_no_reads')) index + 2,
    ];
    expect(errors.map((error) => error.line), expectedLines);
    expect(
      diagnostics.singleWhere((d) => d.code == 'ever_in_widget_build').severity,
      'ERROR',
    );
    for (final code in [
      'obx_missing_reactive_read',
      'rx_in_build_without_obx',
    ]) {
      expect(
        diagnostics.singleWhere((d) => d.code == code).severity,
        'WARNING',
      );
    }
  }, timeout: const Timeout(Duration(minutes: 3)));
}
