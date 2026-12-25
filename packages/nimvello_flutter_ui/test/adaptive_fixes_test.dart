import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello_flutter_ui/nimvello_flutter_ui.dart';

void _resize(WidgetTester tester, double width, [double height = 800]) {
  tester.view.physicalSize = Size(width, height);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

List<ShellDestination> _destinations(int count) => [
  for (var i = 0; i < count; i++)
    ShellDestination(icon: Icons.home, label: 'Item $i'),
];

Widget _masterDetail() => MasterDetail<String>(
  masterBuilder: (context, onSelect) =>
      TextButton(onPressed: () => onSelect('Alpha'), child: const Text('Open')),
  detailBuilder: (context, item) => Material(child: Text('Detail: $item')),
);

void main() {
  group('AdaptiveShell compact app bar', () {
    Widget shell({Widget? drawer, Widget? endDrawer}) => AdaptiveShell(
      destinations: _destinations(2),
      selectedIndex: 0,
      onDestinationSelected: (_) {},
      appBar: AppBar(),
      drawer: drawer,
      endDrawer: endDrawer,
      body: const SizedBox(),
    );

    testWidgets('keeps the drawer and end drawer buttons', (tester) async {
      _resize(tester, 400);
      await tester.pumpWidget(
        MaterialApp(
          home: shell(drawer: const Drawer(), endDrawer: const Drawer()),
        ),
      );
      expect(find.byType(DrawerButton), findsOneWidget);
      expect(find.byType(EndDrawerButton), findsOneWidget);
    });

    testWidgets('keeps the back button on a pushed route', (tester) async {
      _resize(tester, 400);
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(navigatorKey: navigator, home: const SizedBox()),
      );
      navigator.currentState!.push(
        MaterialPageRoute<void>(builder: (_) => shell()),
      );
      await tester.pumpAndSettle();
      expect(find.byType(BackButton), findsOneWidget);
    });
  });

  group('AdaptiveShell rail on short screens', () {
    for (final (name, footer, trailing) in <(String, Widget?, Widget?)>[
      ('plain', null, null),
      ('with slots', const Text('Footer'), const Text('Trailing')),
      ('with an Expanded trailing', null, const Expanded(child: Text('Trail'))),
    ]) {
      testWidgets('scrolls destinations, $name', (tester) async {
        _resize(tester, 700, 320);
        var selected = 0;
        await tester.pumpWidget(
          MaterialApp(
            home: AdaptiveShell(
              destinations: _destinations(8),
              selectedIndex: 0,
              onDestinationSelected: (i) => selected = i,
              brandHeader: const Text('Brand'),
              statusFooter: footer,
              railTrailing: trailing,
              body: const SizedBox(),
            ),
          ),
        );
        expect(tester.takeException(), isNull);
        await tester.ensureVisible(find.text('Item 7'));
        await tester.tap(find.text('Item 7'));
        expect(selected, 7);
        if (footer != null) {
          expect(tester.getBottomLeft(find.text('Footer')).dy, closeTo(320, 8));
        }
      });
    }
  });

  group('ThemePreset.copyWith', () {
    test('keeps the neutral palette', () {
      final copy = ThemePreset.neutral.copyWith(radius: 10);
      expect(copy.light().colorScheme, ThemePreset.neutral.light().colorScheme);
      expect(copy.dark().colorScheme, ThemePreset.neutral.dark().colorScheme);
    });

    test('keeps corporate density', () {
      final copy = ThemePreset.corporate.copyWith(name: 'brand');
      expect(copy.light().listTileTheme.dense, isTrue);
      expect(ThemePreset.aurora.light().listTileTheme.dense, isFalse);
    });

    test('a new seed color takes effect on neutral', () {
      const seed = Color(0xFFB00020);
      final expected = ThemePreset.neutral.light(seedColor: seed).colorScheme;
      final copy = ThemePreset.neutral.copyWith(seedColor: seed);
      expect(copy.light().colorScheme, expected);
    });
  });

  group('MasterDetail widening', () {
    testWidgets('moves the pushed detail into the pane', (tester) async {
      _resize(tester, 500);
      await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: _masterDetail())),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      _resize(tester, 1000);
      await tester.pumpAndSettle();

      expect(find.text('Open'), findsOneWidget);
      expect(find.text('Detail: Alpha'), findsOneWidget);
      expect(
        tester.state<NavigatorState>(find.byType(Navigator)).canPop(),
        isFalse,
      );
    });

    testWidgets('keeps the route while its own width stays compact', (
      tester,
    ) async {
      _resize(tester, 500);
      // A 200 px side panel appears with the wider window.
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => Row(
                children: [
                  if (MediaQuery.sizeOf(context).width > 600)
                    const SizedBox(width: 200),
                  Expanded(child: _masterDetail()),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      _resize(tester, 900);
      await tester.pumpAndSettle();

      expect(find.text('Detail: Alpha'), findsOneWidget);
      expect(find.text('Open'), findsNothing);

      _resize(tester, 1200);
      await tester.pumpAndSettle();
      expect(find.text('Open'), findsOneWidget);
      expect(find.text('Detail: Alpha'), findsOneWidget);
    });
  });

  group('overridable labels', () {
    testWidgets('data table', (tester) async {
      _resize(tester, 1000);
      final semantics = tester.ensureSemantics();
      Widget table(List<String> rows, {bool loading = false}) => MaterialApp(
        theme: ThemePreset.aurora.light(),
        home: Scaffold(
          body: ResponsiveDataTable<String>(
            rows: rows,
            loading: loading,
            selected: const {},
            onSelectionChanged: (_) {},
            onSortChanged: (_) {},
            labels: ResponsiveDataTableLabels(
              loading: 'Chargement',
              noResults: 'Aucun',
              selectAllRows: 'Tout',
              selectRow: (row) => 'Choisir $row',
              rowNumber: (number) => 'ligne $number',
              notSorted: 'non trie',
            ),
            columns: [
              ResponsiveDataColumn(
                id: 'n',
                label: 'Nom',
                sortable: true,
                cell: Text.new,
              ),
            ],
          ),
        ),
      );
      await tester.pumpWidget(table(const ['a']));
      expect(find.bySemanticsLabel('Tout'), findsOneWidget);
      expect(find.bySemanticsLabel('Choisir ligne 1'), findsOneWidget);
      expect(find.bySemanticsLabel('Nom, non trie'), findsOneWidget);
      await tester.pumpWidget(table(const []));
      expect(find.text('Aucun'), findsOneWidget);
      await tester.pumpWidget(table(const [], loading: true));
      expect(find.bySemanticsLabel('Chargement'), findsOneWidget);
      semantics.dispose();
    });

    testWidgets('alert, with a directional accent bar', (tester) async {
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemePreset.aurora.light(),
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: Material(
              child: InlineAlert(
                message: 'Saved',
                statusLabel: 'Info FR',
                closeLabel: 'Fermer',
                onClose: () {},
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.byTooltip('Fermer'), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('Info FR')), findsOneWidget);
      final decoration =
          tester.widget<Container>(find.byType(Container).first).decoration!
              as BoxDecoration;
      expect(decoration.border, isA<BorderDirectional>());
      semantics.dispose();
    });
  });

  for (final (name, trailing) in <(String, Widget)>[
    ('Spacer', const Spacer()),
    (
      'Expanded with a Spacer',
      const Expanded(child: Column(children: [Spacer(), Icon(Icons.help)])),
    ),
    (
      'Expanded with a ListView',
      Expanded(
        child: SizedBox(width: 72, child: ListView(children: const [])),
      ),
    ),
  ]) {
    for (final footer in <Widget?>[null, const Text('status')]) {
      testWidgets('rail lays out a $name trailing, footer: $footer', (
        tester,
      ) async {
        tester.view.physicalSize = const Size(900, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          MaterialApp(
            home: AdaptiveShell(
              destinations: const [
                ShellDestination(icon: Icons.home, label: 'A'),
                ShellDestination(icon: Icons.star, label: 'B'),
              ],
              selectedIndex: 0,
              onDestinationSelected: (_) {},
              railTrailing: trailing,
              statusFooter: footer,
              body: const SizedBox(),
            ),
          ),
        );
        expect(tester.takeException(), isNull);
      });
    }
  }
}
