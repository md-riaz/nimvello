import 'package:nimvello_cli/src/linux_runner.dart';
import 'package:test/test.dart';

const _cmake = r'''
add_executable(${BINARY_NAME} "main.cc")

target_link_libraries(${BINARY_NAME} PRIVATE flutter)
''';

void main() {
  test('links the system unwinder ahead of the engine, once', () {
    final linked = linkSystemUnwinder(_cmake)!;

    expect(linksSystemUnwinder(_cmake), isFalse);
    expect(linksSystemUnwinder(linked), isTrue);
    expect(linked.indexOf('-lgcc_s'), lessThan(linked.indexOf('PRIVATE flu')));
    expect(linkSystemUnwinder(linked), linked);
  });

  test('does not count a commented-out link', () {
    for (final off in [
      '# target_link_options(app PRIVATE "-lgcc_s")\n$_cmake',
      '#[[ target_link_options(app PRIVATE\n "-lgcc_s") ]]\n$_cmake',
    ]) {
      expect(linksSystemUnwinder(off), isFalse);
      expect(linksSystemUnwinder(linkSystemUnwinder(off)!), isTrue);
    }
  });

  test('does not count a link that --as-needed can drop', () {
    for (final dropped in [
      'target_link_libraries(app PRIVATE -lgcc_s)\n$_cmake',
      'target_link_options(app PRIVATE "LINKER:-lgcc_s")\n$_cmake',
      'target_link_options(app PRIVATE\n'
          '  "LINKER:--no-as-needed,--as-needed,-lgcc_s")\n$_cmake',
    ]) {
      expect(linksSystemUnwinder(dropped), isFalse, reason: dropped);
      expect(linksSystemUnwinder(linkSystemUnwinder(dropped)!), isTrue);
    }
  });

  test('keeps the line endings of the file', () {
    final linked = linkSystemUnwinder(_cmake.replaceAll('\n', '\r\n'))!;

    expect(linked.replaceAll('\r\n', ''), isNot(contains('\n')));
  });

  test('leaves a runner it does not know alone', () {
    expect(linkSystemUnwinder('add_executable(app main.cc)\n'), isNull);
  });
}
