import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nimvello/nimvello.dart';
import 'package:nimvello/testing.dart';

/// Holds every write until the test answers it.
class _HeldStorage extends FakeStorage {
  final writes = <Completer<void>>[];

  @override
  Future<void> set(String key, Object value) async {
    final write = Completer<void>();
    writes.add(write);
    await write.future;
    await super.set(key, value);
  }
}

void main() {
  tearDown(Nimvello.reset);

  test('is the system mode until one is chosen', () async {
    await Nimvello.testBoot();

    expect(Nimvello.theme.mode, ThemeMode.system);
  });

  test('stores the mode and starts with it next time', () async {
    final storage = FakeStorage();
    await Nimvello.testBoot(storage: storage);

    await Nimvello.theme.setMode(ThemeMode.dark);
    await Nimvello.testBoot(storage: storage);

    expect(Nimvello.theme.mode, ThemeMode.dark);
  });

  test('starts with the system mode for a value it does not know', () async {
    final storage = FakeStorage();
    await storage.set('nimvello.theme.mode', 'sepia');

    await Nimvello.testBoot(storage: storage);

    expect(Nimvello.theme.mode, ThemeMode.system);
  });

  test('goes back to the stored mode when a write fails', () async {
    final storage = FakeStorage();
    final theme = NimvelloTheme(storage);
    await theme.setMode(ThemeMode.light);
    storage.failure = 'disk full';

    await expectLater(
      theme.setMode(ThemeMode.dark),
      throwsA(isA<StorageException>()),
    );

    expect(theme.mode, ThemeMode.light);
  });

  test('a failed write goes back to one that finished before it', () async {
    final storage = _HeldStorage();
    final theme = NimvelloTheme(storage);
    final dark = theme.setMode(ThemeMode.dark);
    final light = theme.setMode(ThemeMode.light);
    final failed = expectLater(light, throwsA(isA<StorageException>()));
    await pumpEventQueue();

    // The second waits for the first, which is the only one started.
    expect(storage.writes, hasLength(1));
    storage.writes.first.complete();
    await dark;
    await pumpEventQueue();
    storage.writes.last.completeError(
      const StorageException('theme', 'disk full'),
    );
    await failed;

    expect(theme.mode, ThemeMode.dark);
  });

  testWidgets('a MaterialApp in an Obx follows the mode', (tester) async {
    await Nimvello.testBoot();
    await tester.pumpWidget(
      Obx(
        () => MaterialApp(
          themeMode: Nimvello.theme.mode,
          theme: ThemeData.light(),
          darkTheme: ThemeData.dark(),
          home: Builder(
            builder: (context) => Text(Theme.of(context).brightness.name),
          ),
        ),
      ),
    );

    await Nimvello.theme.setMode(ThemeMode.dark);
    await tester.pumpAndSettle();

    expect(find.text('dark'), findsOneWidget);
  });

  test('testBoot installs a fake', () async {
    final theme = FakeTheme(mode: ThemeMode.dark);
    await Nimvello.testBoot(theme: theme);

    expect(Nimvello.theme, same(theme));
    expect(Get.find<NimvelloTheme>(), same(theme));
  });
}
