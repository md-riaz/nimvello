import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello_flutter_ui/nimvello_flutter_ui.dart';

void main() {
  group('AdaptiveCard', () {
    for (final width in [500.0, 700.0, 900.0]) {
      testWidgets(
        'uses ${width < 600 ? 'edge-to-edge' : 'card'} at $width px',
        (tester) async {
          tester.view.physicalSize = Size(width, 700);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: AdaptiveCard(child: const Text('Card child')),
              ),
            ),
          );
          expect(
            find.byType(SurfaceCard),
            width < 600 ? findsNothing : findsOneWidget,
          );
        },
      );
    }
  });

  testWidgets(
    'AdaptiveShell updates compact title and suppresses desktop title',
    (tester) async {
      tester.view.physicalSize = const Size(500, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      Widget shell() => MaterialApp(
        home: AdaptiveShell(
          destinations: const [
            ShellDestination(icon: Icons.home, label: 'Home'),
            ShellDestination(icon: Icons.settings, label: 'Settings'),
          ],
          selectedIndex: 1,
          onDestinationSelected: (_) {},
          appBar: AppBar(
            title: const Text('Page title'),
            actions: const [Icon(Icons.search)],
          ),
          compactActions: const [Icon(Icons.add)],
          nativeWindowTitleBar: true,
          body: const Text('Body'),
        ),
      );
      await tester.pumpWidget(shell());
      expect(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.text('Settings'),
        ),
        findsOneWidget,
      );
      expect(find.byIcon(Icons.search), findsOneWidget);
      expect(find.byIcon(Icons.add), findsOneWidget);

      tester.view.physicalSize = const Size(900, 700);
      await tester.pumpWidget(shell());
      expect(find.byType(NavigationRail), findsOneWidget);
      expect(find.text('Page title'), findsNothing);
      expect(find.byType(VerticalDivider), findsOneWidget);
    },
  );

  group('AdaptiveShell compactOnly', () {
    const destinations = [
      ShellDestination(icon: Icons.call, label: 'Calls'),
      ShellDestination(icon: Icons.dialpad, label: 'Keypad', compactOnly: true),
      ShellDestination(icon: Icons.contacts, label: 'Contacts'),
      ShellDestination(icon: Icons.settings, label: 'Settings'),
    ];

    testWidgets('shows compactOnly in NavigationBar at compact width', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      int? tapped;
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemePreset.aurora.light(),
          home: AdaptiveShell(
            destinations: destinations,
            selectedIndex: 1,
            onDestinationSelected: (i) => tapped = i,
            body: const Text('Body'),
          ),
        ),
      );

      expect(find.byType(NavigationBar), findsOneWidget);
      expect(find.byType(NavigationRail), findsNothing);
      expect(find.text('Keypad'), findsOneWidget);

      await tester.tap(find.text('Contacts'));
      expect(tapped, 2);
    });

    testWidgets('omits compactOnly in NavigationRail and maps indices safely', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(900, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      int? tapped;
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemePreset.aurora.light(),
          home: AdaptiveShell(
            destinations: destinations,
            selectedIndex: 1, // points to compactOnly 'Keypad'
            onDestinationSelected: (i) => tapped = i,
            brandHeader: const Text('Brand'),
            statusFooter: const Text('Online'),
            body: const Text('Body'),
          ),
        ),
      );

      expect(find.byType(NavigationRail), findsOneWidget);
      expect(find.byType(NavigationBar), findsNothing);
      expect(find.text('Keypad'), findsNothing);
      expect(find.text('Brand'), findsOneWidget);
      expect(find.text('Online'), findsOneWidget);

      final rail = tester.widget<NavigationRail>(find.byType(NavigationRail));
      expect(rail.selectedIndex, isNull);
      expect(rail.destinations.length, 3);

      // Tapping 'Contacts' (rail index 1) should report original index 2.
      await tester.tap(find.text('Contacts'));
      expect(tapped, 2);
    });
  });

  group('MasterDetail', () {
    testWidgets('renders side-by-side at wide width and updates detail', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1000, 700);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemePreset.aurora.light(),
          home: Scaffold(
            body: MasterDetail<String>(
              emptyDetail: const Text('Select an item'),
              masterWidth: 280,
              masterBuilder: (context, onSelect) => ListView(
                children: [
                  ListTile(
                    title: const Text('Alpha'),
                    onTap: () => onSelect('Alpha'),
                  ),
                  ListTile(
                    title: const Text('Beta'),
                    onTap: () => onSelect('Beta'),
                  ),
                ],
              ),
              detailBuilder: (context, item) => Text('Detail: $item'),
            ),
          ),
        ),
      );

      expect(find.text('Select an item'), findsOneWidget);
      expect(find.byType(VerticalDivider), findsOneWidget);

      await tester.tap(find.text('Alpha'));
      await tester.pumpAndSettle();

      expect(find.text('Detail: Alpha'), findsOneWidget);
      expect(find.text('Select an item'), findsNothing);
    });

    testWidgets('pushes detail route on compact width', (tester) async {
      tester.view.physicalSize = const Size(500, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemePreset.aurora.light(),
          home: Scaffold(
            body: MasterDetail<String>(
              emptyDetail: const Text('Select an item'),
              masterBuilder: (context, onSelect) => ListView(
                children: [
                  ListTile(
                    title: const Text('Alpha'),
                    onTap: () => onSelect('Alpha'),
                  ),
                ],
              ),
              detailBuilder: (context, item) => Scaffold(
                appBar: AppBar(title: Text(item)),
                body: Text('Detail: $item'),
              ),
            ),
          ),
        ),
      );

      expect(find.text('Select an item'), findsNothing);
      expect(find.byType(VerticalDivider), findsNothing);

      await tester.tap(find.text('Alpha'));
      await tester.pumpAndSettle();

      expect(find.text('Detail: Alpha'), findsOneWidget);
    });
  });

  group('SurfaceCard', () {
    testWidgets('wraps ListTile and InkWell in MaterialType.card safely', (
      tester,
    ) async {
      var tapped = false;
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemePreset.aurora.light(),
          home: Scaffold(
            body: SurfaceCard(
              margin: const EdgeInsets.all(12),
              padding: const EdgeInsets.all(8),
              onTap: () => tapped = true,
              child: const ListTile(
                leading: Icon(Icons.phone),
                title: Text('Call Log'),
              ),
            ),
          ),
        ),
      );

      expect(tester.takeException(), isNull);
      final material = tester.widget<Material>(
        find
            .ancestor(
              of: find.byType(ListTile),
              matching: find.byType(Material),
            )
            .first,
      );
      expect(material.type, MaterialType.card);
      expect(material.clipBehavior, Clip.antiAlias);

      await tester.tap(find.byType(SurfaceCard));
      expect(tapped, isTrue);
    });
  });

  group('SearchField', () {
    testWidgets('clears query and invokes clear callback', (tester) async {
      final controller = TextEditingController(text: 'nimvello');
      var cleared = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SearchField(
              controller: controller,
              onClear: () => cleared = true,
            ),
          ),
        ),
      );
      await tester.tap(find.byTooltip('Clear search'));
      await tester.pump();
      expect(controller.text, isEmpty);
      expect(cleared, isTrue);
      expect(find.byTooltip('Clear search'), findsNothing);
    });

    testWidgets('submits query through search action and keyboard', (
      tester,
    ) async {
      final controller = TextEditingController(text: 'query');
      final results = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SearchField(
              controller: controller,
              onSearch: results.add,
              onSubmitted: results.add,
            ),
          ),
        ),
      );
      await tester.tap(find.byType(TextField));
      await tester.testTextInput.receiveAction(TextInputAction.search);
      expect(results, ['query', 'query']);
    });
  });

  group('ExpansionSection', () {
    for (final scale in [1.0, 2.0]) {
      testWidgets(
        'shows dropdown floating label without overflow at ${scale}x',
        (tester) async {
          await tester.pumpWidget(
            MaterialApp(
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: TextScaler.linear(scale)),
                child: child!,
              ),
              home: Scaffold(
                body: ListView(
                  children: [
                    ExpansionSection(
                      title: const Text('Options'),
                      initiallyExpanded: true,
                      children: [
                        DropdownButtonFormField<String>(
                          decoration: const InputDecoration(
                            labelText: 'Category',
                          ),
                          items: const [
                            DropdownMenuItem(value: 'one', child: Text('One')),
                          ],
                          onChanged: (_) {},
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
          expect(tester.takeException(), isNull);
          expect(find.text('Category'), findsOneWidget);
        },
      );
    }
  });

  testWidgets('TextInputType.none keeps custom keypad field editable', (
    tester,
  ) async {
    final controller = TextEditingController();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TextField(
            controller: controller,
            keyboardType: TextInputType.none,
          ),
        ),
      ),
    );
    await tester.tap(find.byType(TextField));
    await tester.enterText(find.byType(TextField), '42');
    expect(controller.text, '42');
    expect(tester.takeException(), isNull);
  });

  group('ContextMenuRegion', () {
    testWidgets('does not add a focus traversal stop around its child', (
      tester,
    ) async {
      final triggerFocus = FocusNode();
      final followingFocus = FocusNode();
      addTearDown(triggerFocus.dispose);
      addTearDown(followingFocus.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                ContextMenuRegion<String>(
                  items: const [
                    PopupMenuItem(value: 'copy', child: Text('Copy')),
                  ],
                  child: TextButton(
                    focusNode: triggerFocus,
                    onPressed: () {},
                    child: const Text('Row'),
                  ),
                ),
                TextButton(
                  focusNode: followingFocus,
                  onPressed: () {},
                  child: const Text('Next'),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      expect(triggerFocus.hasFocus, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      expect(followingFocus.hasFocus, isTrue);
    });

    testWidgets('anchors keyboard menu to focused descendant geometry', (
      tester,
    ) async {
      final triggerFocus = FocusNode();
      addTearDown(triggerFocus.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ContextMenuRegion<String>(
              items: const [PopupMenuItem(value: 'copy', child: Text('Copy'))],
              child: SizedBox(
                width: 320,
                height: 100,
                child: Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    focusNode: triggerFocus,
                    onPressed: () {},
                    child: const Text('Row'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      triggerFocus.requestFocus();
      await tester.pump();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.f10);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.f10);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(find.text('Copy')).dx, greaterThan(150));
    });

    testWidgets('disabled region ignores keyboard activation', (tester) async {
      final triggerFocus = FocusNode();
      addTearDown(triggerFocus.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ContextMenuRegion<String>(
              enabled: false,
              items: const [PopupMenuItem(value: 'copy', child: Text('Copy'))],
              child: TextButton(
                focusNode: triggerFocus,
                onPressed: () {},
                child: const Text('Row'),
              ),
            ),
          ),
        ),
      );
      triggerFocus.requestFocus();
      await tester.pump();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.f10);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.f10);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pumpAndSettle();
      expect(find.text('Copy'), findsNothing);
    });

    testWidgets(
      'opens from focused trigger with Shift+F10 and restores focus',
      (tester) async {
        final triggerFocus = FocusNode();
        addTearDown(triggerFocus.dispose);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ContextMenuRegion<String>(
                semanticLabel: 'Open row actions',
                items: const [
                  PopupMenuItem(value: 'copy', child: Text('Copy')),
                ],
                child: TextButton(
                  focusNode: triggerFocus,
                  onPressed: () {},
                  child: const Text('Row'),
                ),
              ),
            ),
          ),
        );
        triggerFocus.requestFocus();
        await tester.pump();
        await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.f10);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.f10);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        await tester.pumpAndSettle();
        expect(find.text('Copy'), findsOneWidget);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(triggerFocus.hasFocus, isTrue);
      },
    );

    testWidgets('opens menu on secondary tap and reports selection', (
      tester,
    ) async {
      String? selected;
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemePreset.aurora.light(),
          home: Scaffold(
            body: Center(
              child: ContextMenuRegion<String>(
                items: const [
                  PopupMenuItem(value: 'copy', child: Text('Copy')),
                  PopupMenuItem(value: 'delete', child: Text('Delete')),
                ],
                onSelected: (v) => selected = v,
                child: const SizedBox(
                  width: 200,
                  height: 80,
                  child: Center(child: Text('Target')),
                ),
              ),
            ),
          ),
        ),
      );

      final center = tester.getCenter(find.text('Target'));
      final gesture = await tester.startGesture(
        center,
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
      await gesture.up();
      await tester.pumpAndSettle();

      expect(find.text('Copy'), findsOneWidget);
      expect(find.text('Delete'), findsOneWidget);

      await tester.tap(find.text('Copy'));
      await tester.pumpAndSettle();
      expect(selected, 'copy');
    });

    testWidgets('opens menu on long press and respects enabled: false', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemePreset.aurora.light(),
          home: Scaffold(
            body: Column(
              children: [
                ContextMenuRegion<String>(
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'edit', child: Text('Edit')),
                  ],
                  child: const SizedBox(
                    width: 200,
                    height: 60,
                    child: Center(child: Text('EnabledTarget')),
                  ),
                ),
                const ContextMenuRegion<String>(
                  enabled: false,
                  items: [
                    PopupMenuItem(value: 'hidden', child: Text('Hidden')),
                  ],
                  child: SizedBox(
                    width: 200,
                    height: 60,
                    child: Center(child: Text('DisabledTarget')),
                  ),
                ),
              ],
            ),
          ),
        ),
      );

      await tester.longPress(find.text('DisabledTarget'));
      await tester.pumpAndSettle();
      expect(find.text('Hidden'), findsNothing);

      await tester.longPress(find.text('EnabledTarget'));
      await tester.pumpAndSettle();
      expect(find.text('Edit'), findsOneWidget);
    });
  });
}
