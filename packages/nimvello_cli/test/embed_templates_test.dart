import 'dart:io';

import 'package:nimvello_cli/src/shared/template.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import '../tool/embed_templates.dart';

void main() {
  late Directory templates;

  setUp(() => templates = Directory.systemTemp.createTempSync('templates_'));
  tearDown(() => templates.deleteSync(recursive: true));

  String embed(String path, String text) {
    File(p.join(templates.path, path))
      ..createSync(recursive: true)
      ..writeAsStringSync(text);
    return embedTemplates(templates);
  }

  test('each file is a constant with one literal for each line', () {
    final source = embed('app/my_page.dart.tmpl', "a '\$b' \\ {{c}}\n\td\n");

    expect(source, contains('const appMyPageDart = Template('));
    expect(source, contains("'app/my_page.dart.tmpl',"));
    expect(
      source,
      contains(
        r"'a \'\$b\' \\ {{c}}\n'"
        '\n      '
        r"'\td\n',",
      ),
    );
  });

  test('the line endings of the checkout make no difference', () {
    final lf = embed('a.tmpl', 'one\ntwo\n');

    expect(embed('a.tmpl', 'one\r\ntwo\r\n'), lf);
  });

  test('the formatter leaves the generated file alone', () {
    // The formatter would lay these two out differently.
    embed('short.tmpl', 'x {{a}}\n');
    final source = embed('empty.tmpl', '');
    final output = Directory.systemTemp.createTempSync('generated_');
    addTearDown(() => output.deleteSync(recursive: true));
    final generated = File(p.join(output.path, 'templates.g.dart'))
      ..writeAsStringSync(source);

    final format = Process.runSync(Platform.resolvedExecutable, [
      'format',
      generated.path,
    ]);

    expect(format.exitCode, 0, reason: '${format.stderr}');
    expect(generated.readAsStringSync(), source);
  });

  test('the README and hidden files are no templates', () {
    embed('README.md', '# {{ not a placeholder');

    expect(embed('.DS_Store', 'x'), isNot(contains('const ')));
  });

  test('a file without .tmpl is refused', () {
    expect(() => embed('app/main.dart', ''), throwsFormatException);
  });

  test('braces that are no placeholder are refused', () {
    expect(() => embed('a.tmpl', '{{ name }}'), throwsStateError);
  });

  group('render', () {
    const template = Template('a', '{{x}} and {{y}}, {{x}}');

    test('fills every placeholder in one pass', () {
      expect(template.render({'x': '{{y}}', 'y': '2'}), '{{y}} and 2, {{y}}');
    });

    test('refuses a placeholder without a value', () {
      expect(() => template.render({'x': '1'}), throwsStateError);
    });

    test('refuses a value without a placeholder', () {
      expect(
        () => template.render({'x': '1', 'y': '2', 'z': '3'}),
        throwsStateError,
      );
    });
  });
}
