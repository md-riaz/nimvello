import 'module_full.dart';
import 'module_pages.dart';
import 'templates.g.dart';

/// The ids of an offline module are texts, because the app makes them.
String withIds(bool text, String source) =>
    text ? source.replaceAll(RegExp(r'\bint(?=\??\s+id\b)'), 'String') : source;

String generateSmallModule(
  String name,
  String className,
  bool crud, {
  bool offline = false,
}) => moduleSmallModuleDart.render({
  'name': name,
  'className': className,
  'constness': offline ? '' : 'const ',
  'routes': withIds(offline, generateModuleRoutes(name, className, crud)),
});

String generateSmallRepository(String name, String className) =>
    moduleSmallRepositoryDart.render({'name': name, 'className': className});

String generateSmallController(
  String name,
  String className, {
  bool offline = false,
}) => withIds(
  offline,
  moduleSmallControllerDart.render({
    'name': name,
    'className': className,
    'offlineImport': offline
        ? "import 'package:nimvello_offline/nimvello_offline.dart';\n"
        : '',
    'reads': offline
        ? moduleSmallControllerOfflineDart.render({'className': className})
        : '\n\n  Future<Result<List<${className}Model>>> load() => run(repository.index);\n',
    'showOptions': offline ? ', reportError: false' : '',
  }),
);

/// Points the imports of a `--full` page at the files of a small module.
String generateSmallImports(String name, String page) {
  return page
      .replaceAll("'../controllers/", "'../")
      .replaceAll("'../models/", "'../")
      .replaceAll("'../${name}_routes.dart'", "'../${name}_module.dart'");
}

String generateSmallIndexPage(
  String name,
  String className,
  String title,
  bool crud,
  bool form,
) {
  final page = generateSmallImports(
    name,
    indexPageTemplate(name, className, title, crud),
  );
  if (!form) return page;
  const build = '  @override\n  Widget build(';
  final create =
      '''
  Future<void> _create() async {
    await Nimvello.nav.to<void>('/$name/create');
    if (!mounted) return;
    setState(() {
      _items = widget.controller.load();
    });
  }

''';
  final appBar = "AppBar(title: const Text('$title')";
  const button =
      "IconButton(tooltip: 'Create', onPressed: _create, icon: const Icon(Icons.add))";
  var result = importNimvello(page);
  result = substitute(result, build, '$create$build');
  return substitute(result, appBar, '$appBar, actions: [$button]');
}

String generateSmallFormPage(
  String name,
  String className,
  String title, {
  bool offline = false,
}) => moduleSmallFormPageDart.render({
  'name': name,
  'className': className,
  'title': title,
  'confirmationShow': offline ? 'ConfirmationRequest, ' : '',
  'offlineImport': offline
      ? "import 'package:nimvello_offline/nimvello_offline.dart' show OutboxEntry;\n"
      : '',
  'refusedField': offline
      ? '\n  late final Stream<Map<String, OutboxEntry>> _refused;'
      : '',
  'watchRefused': offline
      ? '\n    _refused = widget.controller.watchRefused();'
      : '',
  'refused': offline
      ? moduleSmallFormPageRefusedDart.render({'className': className})
      : '',
  'unlessRefusedOpen': offline ? '_unlessRefused(' : '',
  'unlessRefusedClose': offline ? ')' : '',
});
