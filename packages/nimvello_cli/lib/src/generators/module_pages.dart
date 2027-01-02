import 'templates.g.dart';

String generateIndexPage(
  String name,
  String className,
  String title,
  bool crud,
  bool form,
) {
  final page = indexPageTemplate(name, className, title, crud);
  if (!form) return page;
  final button =
      "IconButton(tooltip: 'Open form', icon: const Icon(Icons.edit_note), onPressed: () => Nimvello.nav.to<void>('/$name/form')),";
  return substitute(
    crud ? page : importNimvello(page),
    crud ? 'actions: <Widget>[' : "appBar: AppBar(title: const Text('$title'))",
    crud
        ? 'actions: <Widget>[$button'
        : "appBar: AppBar(title: const Text('$title'), actions: [$button])",
  );
}

/// An index without CRUD, which has no import of Nimvello yet.
String importNimvello(String page) {
  if (RegExp(r'\bshow\b[^;]*\bNimvello\b[^;]*;').hasMatch(page)) return page;
  const show = "import 'package:nimvello/nimvello.dart'\n    show ";
  if (page.contains(show)) return substitute(page, show, '${show}Nimvello, ');
  const material = "import 'package:material_ui/material_ui.dart';\n";
  return substitute(
    page,
    material,
    "${material}import 'package:nimvello/nimvello.dart' show Nimvello;\n",
  );
}

/// [source] with the first [from] replaced by [to]. A template that no longer
/// holds [from] is a bug of the CLI, which must not write half a page.
String substitute(String source, String from, String to) {
  if (!source.contains(from)) {
    throw StateError('A template of the CLI lacks: $from');
  }
  return source.replaceFirst(from, to);
}

String indexPageTemplate(
  String name,
  String className,
  String title,
  bool crud,
) => (crud ? moduleFullCrudIndexPageDart : moduleFullIndexPageDart).render({
  'name': name,
  'className': className,
  'title': title,
});

String generateShowPage(String name, String className, String title) =>
    moduleFullShowPageDart.render({
      'name': name,
      'className': className,
      'title': title,
    });

String generateCreatePage(String name, String className, String title) =>
    moduleFullCreatePageDart.render({
      'name': name,
      'className': className,
      'title': title,
    });

String generateEditPage(String name, String className, String title) =>
    moduleFullEditPageDart.render({
      'name': name,
      'className': className,
      'title': title,
    });
