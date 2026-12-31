import 'dart:ui' show Tristate;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:nimvello_desktop/nimvello_desktop.dart';
import 'package:nimvello_desktop/testing.dart';

const _key = DesktopCoordinator.alwaysOnTopKey;

void main() {
  late FakeWindowPort window;
  late FakeDesktopStoragePort storage;

  DesktopCoordinator build() {
    return DesktopCoordinator(
      config: DesktopConfig(
        appId: 'com.test.app',
        appName: 'Test',
        titleBarTheme: const TitleBarTheme(background: Color(0xFFF1F3F4)),
        titleBarFallback: true,
      ),
      window: window,
      storage: storage,
    );
  }

  setUp(() {
    window = FakeWindowPort()..titleBarThemeSupported = false;
    storage = FakeDesktopStoragePort();
  });

  group('DesktopCoordinator', () {
    test('pins, unpins and saves the choice', () async {
      final service = build();
      await service.initialize();
      final seen = <bool>[];
      service.alwaysOnTop.addListener(
        () => seen.add(service.alwaysOnTop.value),
      );

      await service.setAlwaysOnTop(true);
      expect(window.alwaysOnTop, isTrue);
      expect(storage.values[_key], 'true');

      await service.setAlwaysOnTop(false);
      expect(window.alwaysOnTop, isFalse);
      expect(storage.values[_key], 'false');
      expect(seen, [true, false]);
      expect(service.capabilities.alwaysOnTop, isTrue);
    });

    test('an unpin from outside the app is saved', () async {
      final service = build();
      await service.initialize();
      await service.setAlwaysOnTop(true);

      window.alwaysOnTop = false;
      window.onAlwaysOnTopLost!();
      await pumpEventQueue();

      expect(service.alwaysOnTop.value, isFalse);
      expect(storage.values[_key], 'false');
    });

    test('reapplies a saved pin at initialize, and only a pin', () async {
      storage.values[_key] = 'true';
      final service = build();
      await service.initialize();
      expect(window.alwaysOnTop, isTrue);
      expect(service.alwaysOnTop.value, isTrue);

      window = FakeWindowPort()..alwaysOnTop = true;
      storage.values[_key] = 'false';
      await build().initialize();
      expect(window.alwaysOnTop, isTrue, reason: 'the window is left alone');
    });

    test('a restore that fails is a problem, not a failed start', () async {
      storage.values[_key] = 'true';
      window.ignoreAlwaysOnTop = true;
      final service = build();
      await service.initialize();

      expect(service.alwaysOnTop.value, isFalse);
      expect(service.capabilities.window, isTrue);
      expect(service.capabilities.problems, contains('alwaysOnTop'));
      expect(storage.values[_key], 'true');
    });

    test('a storage that cannot be read is a problem', () async {
      storage.failReads = true;
      final service = build();
      await service.initialize();

      expect(service.capabilities.alwaysOnTop, isTrue);
      expect(service.capabilities.problems, contains('alwaysOnTop'));
    });

    test('an ignored change leaves state and saved choice alone', () async {
      final service = build();
      await service.initialize();
      await service.setAlwaysOnTop(true);
      window.ignoreAlwaysOnTop = true;

      await expectLater(service.setAlwaysOnTop(false), throwsUnsupportedError);
      expect(service.alwaysOnTop.value, isTrue);
      expect(storage.values[_key], 'true');

      window.ignoreAlwaysOnTop = false;
      await service.setAlwaysOnTop(false);
      expect(service.alwaysOnTop.value, isFalse);
    });

    test('a failed save keeps the pin and records a problem', () async {
      final service = build();
      await service.initialize();
      storage.failWrites = true;

      await service.setAlwaysOnTop(true);
      expect(service.alwaysOnTop.value, isTrue);
      expect(service.capabilities.problems, contains('alwaysOnTop'));

      storage.failWrites = false;
      await service.setAlwaysOnTop(true);
      expect(service.capabilities.problems, isNot(contains('alwaysOnTop')));
    });

    test('is unsupported where the window cannot pin', () async {
      storage.values[_key] = 'true';
      window.supportsAlwaysOnTop = false;
      final service = build();
      await service.initialize();

      expect(service.capabilities.alwaysOnTop, isFalse);
      expect(service.capabilities.problems, contains('alwaysOnTop'));
      await expectLater(service.setAlwaysOnTop(true), throwsUnsupportedError);
      expect(service.alwaysOnTop.value, isFalse);
    });

    test('is unsupported without a window', () async {
      window.supported = false;
      final service = build();
      await service.initialize();

      expect(service.capabilities.alwaysOnTop, isFalse);
      await expectLater(service.setAlwaysOnTop(true), throwsUnsupportedError);
    });

    test('stays pinned through hide, show and compact mode', () async {
      window.currentBounds = const WindowBounds(
        x: 0,
        y: 0,
        width: 800,
        height: 600,
      );
      final service = build();
      await service.initialize();
      await service.setAlwaysOnTop(true);

      await service.hide();
      await service.show();
      await service.toggleCompactWindow(const Size(300, 200));
      await service.toggleCompactWindow(const Size(300, 200));

      expect(window.alwaysOnTop, isTrue);
      expect(service.alwaysOnTop.value, isTrue);
    });
  });

  group('AlwaysOnTopButton', () {
    Future<void> pumpBare(WidgetTester tester, DesktopService service) {
      // No Overlay, Navigator or app above it.
      return tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Center(child: AlwaysOnTopButton(service: service)),
        ),
      );
    }

    testWidgets('toggles and reports the state', (tester) async {
      final semantics = tester.ensureSemantics();
      final service = build();
      await service.initialize();
      await pumpBare(tester, service);
      final button = find.bySemanticsLabel('Always on top');

      Tristate toggled() =>
          tester.getSemantics(button).flagsCollection.isToggled;

      expect(toggled(), Tristate.isFalse);
      await tester.tap(button);
      await tester.pump();
      expect(window.alwaysOnTop, isTrue);
      expect(toggled(), Tristate.isTrue);

      await service.setAlwaysOnTop(false);
      await tester.pump();
      expect(toggled(), Tristate.isFalse);
      semantics.dispose();
    });

    testWidgets('stays as it was when the change is ignored', (tester) async {
      final service = build();
      await service.initialize();
      window.ignoreAlwaysOnTop = true;
      await pumpBare(tester, service);

      await tester.tap(find.bySemanticsLabel('Always on top'));
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(service.alwaysOnTop.value, isFalse);
    });

    testWidgets('appears once initialization reports support', (tester) async {
      final service = build();
      await pumpBare(tester, service);
      expect(find.bySemanticsLabel('Always on top'), findsNothing);

      await service.initialize();
      await tester.pump();
      expect(find.bySemanticsLabel('Always on top'), findsOneWidget);
    });

    testWidgets('renders nothing where unsupported', (tester) async {
      window.supportsAlwaysOnTop = false;
      final service = build();
      await service.initialize();
      await pumpBare(tester, service);

      expect(find.bySemanticsLabel('Always on top'), findsNothing);
      expect(tester.getSize(find.byType(AlwaysOnTopButton)), Size.zero);
    });

    testWidgets('renders nothing without a desktop service', (tester) async {
      Get.reset();
      await tester.pumpWidget(
        const Directionality(
          textDirection: TextDirection.ltr,
          child: Center(child: AlwaysOnTopButton()),
        ),
      );

      expect(tester.getSize(find.byType(AlwaysOnTopButton)), Size.zero);
    });
  });

  group('TitleBarFrame', () {
    Future<void> pumpFrame(
      WidgetTester tester, {
      required bool showButton,
    }) async {
      final service = build();
      await service.initialize();
      await tester.pumpWidget(
        TitleBarFrame(
          service: service,
          windowActions: _WindowActions(),
          showAlwaysOnTopButton: showButton,
          child: const SizedBox.expand(),
        ),
      );
    }

    testWidgets('has no pin button by default', (tester) async {
      await pumpFrame(tester, showButton: false);

      expect(find.bySemanticsLabel('Minimize'), findsOneWidget);
      expect(find.byType(AlwaysOnTopButton), findsNothing);
    });

    testWidgets('places the pin button left of Minimize', (tester) async {
      await pumpFrame(tester, showButton: true);
      final pin = find.bySemanticsLabel('Always on top');

      expect(
        tester.getRect(pin).right,
        tester.getRect(find.bySemanticsLabel('Minimize')).left,
      );
      await tester.tap(pin);
      await tester.pump();
      expect(window.alwaysOnTop, isTrue);
    });
  });
}

class _WindowActions implements TitleBarWindowActions {
  @override
  bool get isMaximized => false;

  @override
  bool get isFullScreen => false;

  @override
  VoidCallback addStateListener(VoidCallback listener) => () {};

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
