const destinationsGetter =
    'static Map<String, ShellDestination> get _destinations => {';

const crudImportsMarker = '// nimvello:crud-imports';

const crudRoutesMarker = '      // nimvello:crud-routes';

const crudDestinationsMarker = '    // nimvello:crud-destinations';

/// The route of the page that `make:module --form` adds, with what
/// `app_router.dart` needs to open it.
class FormRoute {
  FormRoute(String name, String className, {required bool full})
    // In a `--full` module, `/create` belongs to the CRUD create page.
    : path = '/$name/${full ? 'form' : 'create'}',
      pattern = "(['', '$name', '${full ? 'form' : 'create'}'], _)",
      page = '${className}FormPage',
      imports = [
        if (!full) "import '../modules/$name/${name}_module.dart';",
        "import '../modules/$name/pages/${name}_form_page.dart';",
      ].join('\n'),
      builder = full
          ? '''MaterialPageRoute<void>(
        settings: settings,
        builder: (_) => const ${className}FormPage(),
      )'''
          : '''page(
        settings,
        create: ${className}Module.controller,
        builder: (controller) => ${className}FormPage(controller: controller),
      )''';

  final String path;
  final String pattern;
  final String page;
  final String imports;
  final String builder;

  String get routeCase => '      $pattern => $builder,';
}

/// [source] with each text of [inserts] above its marker line, or `null` when a
/// marker is not there exactly once.
String? insertAtMarkers(String source, Map<String, String> inserts) {
  final newline = source.contains('\r\n') ? '\r\n' : '\n';
  var updated = source;
  for (final MapEntry(key: marker, value: text) in inserts.entries) {
    final line = RegExp('^${RegExp.escape(marker)}(?=\\r?\$)', multiLine: true);
    if (line.allMatches(source).length != 1) return null;
    updated = updated.replaceFirst(
      line,
      '${text.replaceAll('\n', newline)}$newline$marker',
    );
  }
  return updated;
}
