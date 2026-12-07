import 'dart:io';

import 'package:test/test.dart';

import '../analyze_fixture.dart';

const source = '''
class Colors {
  static const red = 1;
  static const transparent = 0;
}
class Color { const Color(int value); }
class EdgeInsets {
  const EdgeInsets.all(num value);
  const EdgeInsets.symmetric({num? horizontal, num? vertical});
  const EdgeInsets.only({num? left, num? right});
}
class SizedBox { const SizedBox({num? width, num? height, Object? child}); }
void example(num dynamicValue) {
  Colors.red;
  // ignore: nimvello_lints/hardcoded_ui_color
  Colors.red;
  Colors.transparent;
  const Color(0xFF00FF00);
  const Color(123);
  const EdgeInsets.all(8);
  const EdgeInsets.symmetric(horizontal: 0, vertical: 2.5);
  const EdgeInsets.only(left: -4, right: 0.0);
  const SizedBox(width: 10, height: 0);
  SizedBox(width: dynamicValue, child: 12);
}
''';

void main() {
  test(
    'reports UI color and spacing warnings and honors file exclusions',
    () async {
      final workspace = Directory.systemTemp.createTempSync(
        'nimvello_ui_lints_',
      );
      addTearDown(() => workspace.deleteSync(recursive: true));
      final cases = {
        'lib/pages/home.dart': (colors: 2, spacing: 4),
        'lib/modules/home.dart': (colors: 2, spacing: 0),
        'lib/home_widget.dart': (colors: 2, spacing: 4),
        'lib/widgets/home.dart': (colors: 2, spacing: 4),
        'lib/home_page.dart': (colors: 2, spacing: 4),
        'lib/resources/theme/widgets/home_page.dart': (colors: 0, spacing: 0),
        'test/widgets/home_page.dart': (colors: 0, spacing: 0),
        'lib/data/home.dart': (colors: 0, spacing: 0),
      };
      for (final path in cases.keys) {
        File.fromUri(workspace.uri.resolve(path))
          ..createSync(recursive: true)
          ..writeAsStringSync(source);
      }

      final diagnostics = await analyzeFixture(workspace);
      for (final MapEntry(key: path, value: expected) in cases.entries) {
        final fileDiagnostics = diagnostics.where(
          (diagnostic) =>
              diagnostic.file == workspace.uri.resolve(path).toFilePath(),
        );
        expect(
          fileDiagnostics.where((d) => d.code == 'hardcoded_ui_color'),
          hasLength(expected.colors),
          reason: '$path\n$diagnostics',
        );
        expect(
          fileDiagnostics.where((d) => d.code == 'hardcoded_spacing'),
          hasLength(expected.spacing),
          reason: path,
        );
        expect(fileDiagnostics.every((d) => d.severity == 'WARNING'), isTrue);
      }
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );
}
