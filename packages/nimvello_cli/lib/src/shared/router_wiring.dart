import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../generators/routes.dart';
import 'project_plan.dart';

const destinationsGetter =
    'static Map<String, ShellDestination> get _destinations => {';

const crudImportsMarker = '// nimvello:crud-imports';

const crudRoutesMarker = '      // nimvello:crud-routes';

const crudDestinationsMarker = '    // nimvello:crud-destinations';

void wireCrudRoutes(
  ProjectPlan plan,
  String name,
  String className,
  String title, {
  required bool full,
  required bool textIds,
  required bool retainedSource,
}) {
  final path = p.join('lib', 'app', 'routes', 'app_router.dart');
  var source = readRouter(plan, path);
  // A small module that had only `--form` has the create route already, in the
  // exact words of the CLI. The CRUD routes replace it.
  if (!full) {
    final form = FormRoute(name, className, full: false);
    final newline = source.contains('\r\n') ? '\r\n' : '\n';
    final added = [
      for (final text in [form.imports, form.routeCase])
        '${text.replaceAll('\n', newline)}$newline',
    ];
    if (added.every(source.contains)) {
      for (final text in added) {
        source = source.replaceFirst(text, '');
      }
    }
  }
  final moduleImport = '../modules/$name/${name}_module.dart';
  final indexRoute = '${className}Routes.index';
  final indexCase = "(['', '$name'], _)";
  final createCase = "(['', '$name', 'create'], _)";
  final showCase = textIds
      ? "(['', '$name', final id], _)"
      : "(['', '$name', _], final int id)";
  final editCase = textIds
      ? "(['', '$name', final id, 'edit'], _)"
      : "(['', '$name', _, 'edit'], final int id)";
  final pages = full
      ? ['index', 'create', 'show', 'edit']
      : ['index', 'form', 'show'];
  final createPage = full ? 'Create' : 'Form';
  final editPage = full ? 'Edit' : 'Form';
  final imports = [
    "import '$moduleImport';",
    if (full) "import '../modules/$name/${name}_routes.dart';",
    for (final page in pages)
      "import '../modules/$name/pages/${name}_${page}_page.dart';",
  ].join('\n');
  final routes =
      '''      $indexCase => page(
        settings,
        create: ${className}Module.controller,
        builder: (controller) => _shell(
          $indexRoute,
          ${className}IndexPage(controller: controller),
        ),
      ),
      $createCase => page(
        settings,
        create: ${className}Module.controller,
        builder: (controller) => $className${createPage}Page(controller: controller),
      ),
      $showCase => page(
        settings,
        create: ${className}Module.controller,
        builder: (controller) => ${className}ShowPage(controller: controller, id: id),
      ),
      $editCase => page(
        settings,
        create: ${className}Module.controller,
        builder: (controller) => $className${editPage}Page(controller: controller, id: id),
      ),''';
  // The map of an app from an earlier version is const.
  // Only looks for the name. A module with plain texts does not read lang/, so
  // a file that is not UTF-8 must not stop it here.
  final english = p.join('lang', 'en.json');
  final translated =
      source.contains(destinationsGetter) &&
      plan.exists(english) &&
      utf8
          .decode(plan.readBytes(english), allowMalformed: true)
          .contains('"$name"');
  final destination =
      '''    $indexRoute: ShellDestination(
      icon: Icons.folder_outlined,
      label: ${translated ? "'$name.title'.trans()" : "'$title'"},
    ),''';
  if (source.contains(moduleImport) &&
      [indexCase, createCase, showCase, editCase].every(source.contains) &&
      source.contains('$indexRoute: ShellDestination(')) {
    plan.say('CRUD routes for /$name are already registered.');
    return;
  }

  final appRoutes = p.join('lib', 'app', 'routes', 'app_routes.dart');
  final reservedPath = RegExp('''["']/$name(?:["'/])''');
  final updated = insertAtMarkers(source, {
    crudImportsMarker: imports,
    crudRoutesMarker: routes,
    crudDestinationsMarker: destination,
  });
  if (retainedSource ||
      source.contains(moduleImport) ||
      source.contains('${className}Routes') ||
      !source.contains('return switch ((segments, id)) {') ||
      !(source.contains(destinationsGetter) ||
          source.contains('static const _destinations = {')) ||
      !source.contains('static Widget _shell(String route, Widget body)') ||
      reservedPath.hasMatch(source) ||
      reservedPath.hasMatch(plan.readIfExists(appRoutes)) ||
      updated == null) {
    plan.say(
      'Register /$name, /$name/create, /$name/<id> and '
      '/$name/<id>/edit in your app router using ${className}Module.controller. '
      'See the manual routing steps in the Nimvello scaffolding docs.',
    );
    return;
  }
  plan
    ..write(path, updated)
    ..say('Registered /$name in $path and the app navigation.');
}

String readRouter(ProjectPlan plan, String path) =>
    plan.typeOf(path) == FileSystemEntityType.file ? plan.read(path) : '';

void wireFormRoute(
  ProjectPlan plan,
  FormRoute route, {
  required bool compatible,
}) {
  final path = p.join('lib', 'app', 'routes', 'app_router.dart');
  final source = readRouter(plan, path);
  if (source.contains(route.pattern) && source.contains(route.page)) {
    plan.say('The route ${route.path} is already registered.');
    return;
  }
  final updated = insertAtMarkers(source, {
    // The CRUD routes of a --full module do not import the form page.
    crudImportsMarker: route.imports,
    crudRoutesMarker: route.routeCase,
  });
  final taken = RegExp('''["']${route.path}["'/?]''');
  if (!compatible ||
      updated == null ||
      source.contains(route.pattern) ||
      !source.contains('return switch ((segments, id)) {') ||
      taken.hasMatch(source) ||
      taken.hasMatch(
        plan.readIfExists(p.join('lib', 'app', 'routes', 'app_routes.dart')),
      )) {
    plan.say(
      'Register ${route.path} in your app router. A newly generated index '
      'page opens the form there. In a generated router, this case does it:\n'
      '${route.routeCase}\n'
      'with these imports:\n${route.imports}',
    );
    return;
  }
  plan
    ..write(path, updated)
    ..say('Registered ${route.path} in $path.');
}
