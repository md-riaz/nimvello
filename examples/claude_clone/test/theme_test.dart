import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello/nimvello.dart';
import 'package:nimvello_flutter_ui/nimvello_flutter_ui.dart';

import 'package:claude_clone/resources/theme/claude_theme.dart';

void main() {
  for (final dark in [false, true]) {
    testWidgets('Material services and tokens are available (dark: $dark)', (
      tester,
    ) async {
      await tester.pumpWidget(
        GetMaterialApp(
          builder: (context, child) => MaterialApp(
            theme: ClaudeTheme.light(),
            darkTheme: ClaudeTheme.dark(),
            themeMode: dark ? ThemeMode.dark : ThemeMode.light,
            builder: (context, _) => child!,
          ),
          home: Builder(
            builder: (context) {
              expect(
                DesignTokens.of(context),
                dark ? DesignTokens.dark : DesignTokens.light,
              );
              expect(StatusColors.of(context), isNotNull);
              expect(MaterialLocalizations.of(context), isNotNull);
              expect(ScaffoldMessenger.maybeOf(context), isNotNull);
              return Scaffold(body: Text('Ready'));
            },
          ),
        ),
      );
      expect(find.text('Ready'), findsOneWidget);
    });
  }
}
