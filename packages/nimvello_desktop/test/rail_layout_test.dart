import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello_desktop/nimvello_desktop.dart';

/// Counts how often a subtree is laid out or asked for its intrinsic size.
class _LayoutProbe extends SingleChildRenderObjectWidget {
  const _LayoutProbe({required this.counts, required super.child});

  final _LayoutCounts counts;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderLayoutProbe(counts);
}

class _LayoutCounts {
  int layouts = 0;
  int intrinsics = 0;
}

class _RenderLayoutProbe extends RenderProxyBox {
  _RenderLayoutProbe(this.counts);

  final _LayoutCounts counts;

  @override
  void performLayout() {
    counts.layouts++;
    super.performLayout();
  }

  @override
  double computeMinIntrinsicHeight(double width) {
    counts.intrinsics++;
    return super.computeMinIntrinsicHeight(width);
  }

  @override
  double computeMaxIntrinsicHeight(double width) {
    counts.intrinsics++;
    return super.computeMaxIntrinsicHeight(width);
  }
}

void main() {
  const railKey = Key('rail');
  const footerKey = Key('footer');
  const bodyKey = Key('body');
  const rail = SizedBox(key: railKey, height: 300);
  const footer = SizedBox(key: footerKey, height: 50);
  const body = SizedBox(key: bodyKey);
  const layout = DesktopRailLayout(rail: rail, railFooter: footer, body: body);

  Future<void> resize(WidgetTester tester, Size size) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
  }

  Widget app(
    Widget child, {
    TextScaler textScaler = TextScaler.noScaling,
    TextDirection textDirection = TextDirection.ltr,
  }) => MediaQuery(
    data: MediaQueryData(textScaler: textScaler),
    child: Directionality(textDirection: textDirection, child: child),
  );

  testWidgets('fills the height and keeps the footer at the bottom', (
    tester,
  ) async {
    await resize(tester, const Size(1000, 600));
    await tester.pumpWidget(app(layout));

    expect(tester.getRect(find.byKey(railKey)).top, 0);
    expect(tester.getSize(find.byKey(railKey)).width, 80);
    expect(tester.getRect(find.byKey(footerKey)).bottom, 600);
    expect(
      tester.getRect(find.byKey(bodyKey)),
      const Rect.fromLTRB(80, 0, 1000, 600),
    );
  });

  testWidgets('scrolls the rail alone when the window is short', (
    tester,
  ) async {
    await resize(tester, const Size(1000, 200));
    await tester.pumpWidget(app(layout));
    expect(tester.takeException(), isNull);
    expect(tester.getRect(find.byKey(footerKey)).bottom, 350);

    await tester.drag(find.byKey(railKey), const Offset(0, -500));
    await tester.pump();

    expect(tester.getRect(find.byKey(footerKey)).bottom, 200);
    expect(tester.getRect(find.byKey(bodyKey)).top, 0);
  });

  testWidgets('a window resize does not measure or lay out the rail again', (
    tester,
  ) async {
    final counts = _LayoutCounts();
    await resize(tester, const Size(1000, 600));
    await tester.pumpWidget(
      app(
        DesktopRailLayout(
          rail: _LayoutProbe(counts: counts, child: rail),
          railFooter: footer,
          body: body,
        ),
      ),
    );
    expect(counts.layouts, 1);

    for (var step = 1; step <= 120; step++) {
      await tester.binding.setSurfaceSize(Size(1000.0 - step, 600.0 - step));
      await tester.pump();
    }

    expect(tester.getRect(find.byKey(footerKey)).bottom, 480);
    expect(counts.layouts, 1);
    expect(counts.intrinsics, 0);
  });

  testWidgets('widens the rail with larger text, up to the limit', (
    tester,
  ) async {
    await resize(tester, const Size(1000, 600));
    for (final (scale, width) in [(0.8, 80.0), (1.25, 100.0), (3.0, 120.0)]) {
      await tester.pumpWidget(
        app(
          const DesktopRailLayout(rail: rail, body: body),
          textScaler: TextScaler.linear(scale),
        ),
      );
      expect(
        tester.getSize(find.byKey(railKey)).width,
        moreOrLessEquals(width),
        reason: 'text scale $scale',
      );
    }
  });

  testWidgets('puts the rail on the right in right-to-left layouts', (
    tester,
  ) async {
    await resize(tester, const Size(1000, 600));
    await tester.pumpWidget(
      app(
        const DesktopRailLayout(
          rail: rail,
          divider: SizedBox(width: 1),
          body: body,
        ),
        textDirection: TextDirection.rtl,
      ),
    );

    expect(tester.getRect(find.byKey(railKey)).right, 1000);
    expect(tester.getRect(find.byKey(bodyKey)).right, 919);
  });

  testWidgets('tab visits the whole rail before the body', (tester) async {
    final visited = <String>[];
    Widget item(String name) => Focus(
      onFocusChange: (focused) {
        if (focused) visited.add(name);
      },
      child: const SizedBox(height: 40),
    );

    await resize(tester, const Size(1000, 600));
    await tester.pumpWidget(
      WidgetsApp(
        color: const Color(0xFFFFFFFF),
        builder: (context, _) => FocusScope(
          autofocus: true,
          child: DesktopRailLayout(
            rail: Column(children: [item('rail 1'), item('rail 2')]),
            railFooter: item('footer'),
            body: Column(children: [item('body 1'), item('body 2')]),
          ),
        ),
      ),
    );

    for (var i = 0; i < 5; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
    }

    expect(visited, ['rail 1', 'rail 2', 'footer', 'body 1', 'body 2']);
  });
}
