import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello_desktop/nimvello_desktop.dart';
import 'package:nimvello_desktop/testing.dart';

class _FakeWindowActions implements TitleBarWindowActions {
  @override
  bool isMaximized = false;

  @override
  bool isFullScreen = false;

  int minimizeCalls = 0;
  int maximizeCalls = 0;
  int unmaximizeCalls = 0;
  int closeCalls = 0;
  int dragCalls = 0;
  int doubleClickCalls = 0;
  final List<Offset> systemMenuPositions = [];
  final List<VoidCallback> _listeners = [];

  @override
  void minimize() => minimizeCalls++;

  @override
  void maximize() {
    maximizeCalls++;
    isMaximized = true;
    for (final listener in List.of(_listeners)) {
      listener();
    }
  }

  @override
  void unmaximize() {
    unmaximizeCalls++;
    isMaximized = false;
    for (final listener in List.of(_listeners)) {
      listener();
    }
  }

  @override
  void close() => closeCalls++;

  @override
  void startDragging() => dragCalls++;

  @override
  void performTitleBarDoubleClick() => doubleClickCalls++;

  @override
  void showSystemMenu(Offset globalPosition) =>
      systemMenuPositions.add(globalPosition);

  @override
  VoidCallback addStateListener(VoidCallback listener) {
    _listeners.add(listener);
    return () => _listeners.remove(listener);
  }
}

DesktopCoordinator _buildCoordinator({
  required FakeWindowPort window,
  TitleBarTheme? theme,
  bool fallback = true,
}) {
  return DesktopCoordinator(
    config: DesktopConfig(
      appId: 'com.test.app',
      appName: 'Test App',
      titleBarTheme: theme,
      titleBarFallback: fallback,
    ),
    window: window,
    tray: FakeTrayPort(),
    autoStart: FakeAutoStartPort(),
    singleInstance: FakeSingleInstancePort(),
    links: FakeLinkPort(),
    power: FakePowerPort(),
  );
}

void main() {
  testWidgets('renders only child when native caption mode is active', (
    tester,
  ) async {
    final window = FakeWindowPort()..titleBarThemeSupported = true;
    final coordinator = _buildCoordinator(
      window: window,
      theme: const TitleBarTheme(background: Color(0xFFF1F3F4)),
    );
    await coordinator.initialize();

    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: TitleBarFrame(
          service: coordinator,
          windowActions: _FakeWindowActions(),
          title: const Text('My App'),
          child: const Text('Body'),
        ),
      ),
    );

    expect(find.text('Body'), findsOneWidget);
    expect(find.text('My App'), findsNothing);
    expect(find.bySemanticsLabel('Minimize'), findsNothing);
    expect(find.bySemanticsLabel('Maximize'), findsNothing);
    expect(find.bySemanticsLabel('Close'), findsNothing);
  });

  testWidgets(
    'renders themed Flutter caption fallback and updates reactively',
    (tester) async {
      final window = FakeWindowPort()..titleBarThemeSupported = false;
      const light = TitleBarTheme(
        background: Color(0xFFF1F3F4),
        foreground: Color(0xFF202124),
        border: Color(0xFFE2E5E9),
      );
      const dark = TitleBarTheme(
        background: Color(0xFF202020),
        foreground: Color(0xFFF3F3F3),
        border: Color(0xFF424242),
      );
      final coordinator = _buildCoordinator(window: window, theme: light);
      await coordinator.initialize();

      await tester.pumpWidget(
        TitleBarFrame(
          service: coordinator,
          windowActions: _FakeWindowActions(),
          title: const Text('PBXBD'),
          child: const Text('Body'),
        ),
      );

      expect(find.text('PBXBD'), findsOneWidget);
      expect(find.text('Body'), findsOneWidget);
      expect(find.bySemanticsLabel('Minimize'), findsOneWidget);
      expect(find.bySemanticsLabel('Maximize'), findsOneWidget);
      expect(find.bySemanticsLabel('Close'), findsOneWidget);

      final lightBox = tester
          .widgetList<DecoratedBox>(find.byType(DecoratedBox))
          .map((box) => box.decoration)
          .whereType<BoxDecoration>()
          .firstWhere((d) => d.color != null);
      expect(lightBox.color, const Color(0xFFF1F3F4));

      await coordinator.setTitleBarTheme(dark);
      await tester.pump();

      final darkBox = tester
          .widgetList<DecoratedBox>(find.byType(DecoratedBox))
          .map((box) => box.decoration)
          .whereType<BoxDecoration>()
          .firstWhere((d) => d.color != null);
      expect(darkBox.color, const Color(0xFF202020));
    },
  );

  testWidgets('handles drag, double-click, and caption button clicks', (
    tester,
  ) async {
    final window = FakeWindowPort()..titleBarThemeSupported = false;
    final coordinator = _buildCoordinator(
      window: window,
      theme: const TitleBarTheme(background: Color(0xFFF1F3F4)),
    );
    await coordinator.initialize();
    final actions = _FakeWindowActions();

    await tester.pumpWidget(
      WidgetsApp(
        color: const Color(0xFFFFFFFF),
        builder: (_, _) => TitleBarFrame(
          service: coordinator,
          windowActions: actions,
          title: const Text('App'),
          child: const SizedBox.expand(),
        ),
      ),
    );

    // Drag on title bar
    await tester.drag(find.text('App'), const Offset(20, 0));
    expect(actions.dragCalls, 1);

    // Double-click title bar to maximize/restore
    await tester.tap(find.text('App'));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.text('App'));
    await tester.pumpAndSettle();
    expect(actions.doubleClickCalls, 1);

    // Minimize
    await tester.tap(find.bySemanticsLabel('Minimize'));
    await tester.pump();
    expect(actions.minimizeCalls, 1);

    // Maximize -> updates label to Restore -> Unmaximize
    await tester.tap(find.bySemanticsLabel('Maximize'));
    await tester.pump();
    expect(actions.maximizeCalls, 1);
    expect(find.bySemanticsLabel('Restore'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('Restore'));
    await tester.pump();
    expect(actions.unmaximizeCalls, 1);
    expect(find.bySemanticsLabel('Maximize'), findsOneWidget);

    // Close
    await tester.tap(find.bySemanticsLabel('Close'));
    await tester.pump();
    expect(actions.closeCalls, 1);
  });

  testWidgets('supports keyboard focus and activation on caption buttons', (
    tester,
  ) async {
    final window = FakeWindowPort()..titleBarThemeSupported = false;
    final coordinator = _buildCoordinator(
      window: window,
      theme: const TitleBarTheme(background: Color(0xFFF1F3F4)),
    );
    await coordinator.initialize();
    final actions = _FakeWindowActions();

    await tester.pumpWidget(
      WidgetsApp(
        color: const Color(0xFFFFFFFF),
        builder: (_, _) => TitleBarFrame(
          service: coordinator,
          windowActions: actions,
          title: const Text('App'),
          child: const SizedBox.expand(),
        ),
      ),
    );

    // Focus Minimize, activate with Enter
    final minimizeElement = tester.element(
      find.descendant(
        of: find.bySemanticsLabel('Minimize'),
        matching: find.byType(GestureDetector),
      ),
    );
    Focus.of(minimizeElement).requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(actions.minimizeCalls, 1);

    // Tab to Maximize, activate with Space
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(actions.maximizeCalls, 1);

    // Tab to Close, activate with Enter
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(actions.closeCalls, 1);
  });
}
