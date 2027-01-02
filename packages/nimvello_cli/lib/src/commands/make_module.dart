import 'dart:io';

import 'package:nimvello_cli/nimvello_cli.dart';
import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

import '../generators/database.dart';
import '../generators/module_fields.dart';
import '../generators/module_full.dart';
import '../generators/module_pages.dart';
import '../generators/module_small.dart';
import '../generators/offline_module.dart';
import '../generators/routes.dart';
import '../shared/args.dart';
import '../shared/failure.dart';
import '../shared/files.dart';
import '../shared/migrations.dart';
import '../shared/module_map.dart';
import '../shared/naming.dart';
import '../shared/project_plan.dart';
import '../shared/pubspec_yaml.dart';
import '../shared/router_wiring.dart';
import '../shared/translator.dart';
import 'install.dart';

void runMakeModule(List<String> raw) {
  final plan = ProjectPlan();
  _planModule(plan, raw);
  plan.apply();
}

void _planModule(ProjectPlan plan, List<String> raw) {
  final parsed = CliArgs(raw)
    ..parse(
      flags: {'crud', 'form', 'full', 'offline'},
      maxPositional: raw.length,
    );
  if (parsed.json) invalidArgument('Unknown option: --json');
  for (final arg in parsed.positional) {
    if (arg.startsWith('-')) invalidArgument('Unknown option: $arg');
  }
  if (parsed.positional.isEmpty) fail('Missing module name.');
  final appPubspec = File('pubspec.yaml');
  if (!appPubspec.existsSync()) {
    fail('Run this inside a Nimvello app (no pubspec.yaml found).');
  }
  if (!pubspecDeclaresDependency(appPubspec.readAsStringSync(), 'nimvello')) {
    fail('Run this inside a Nimvello app: `nimvello` is not in dependencies.');
  }
  // The name comes first, then the fields, wherever the flags were written.
  final args = [...parsed.positional, ...raw.where((a) => a.startsWith('--'))];
  final name = snakeCase(args.first);
  final className = pascalCase(name);
  final title = titleCase(name);
  final base = p.join('lib', 'app', 'modules', name);
  final fields = moduleFields(args, base);
  // An existing module keeps the layout it was made with.
  final small = File(p.join(base, '${name}_controller.dart')).existsSync();
  final hasOfflineRepository = plan
      .readIfExists(p.join(base, '${name}_repository.dart'))
      .contains('extends OfflineFirstRepository<');
  final offline = args.contains('--offline') || hasOfflineRepository;
  if (args.contains('--offline')) {
    if (args.contains('--full')) fail('Use --offline or --full, not both.');
    if (sqlKeywords.contains(name)) {
      fail('$name is a word of SQL. Use the plural, or another name.');
    }
    if (Directory(base).existsSync() && !hasOfflineRepository) {
      fail(
        'Module $name was made without --offline. Generate the offline module '
        'under a different name.',
      );
    }
  }
  final crud = args.contains('--crud') || offline;
  if (small && args.contains('--full')) {
    fail(
      'Module $name was made without --full. Add the layers it needs by hand, '
      'or generate a --full module under a different name.',
    );
  }
  final full =
      !small &&
      (args.contains('--full') ||
          Directory(p.join(base, 'controllers')).existsSync() ||
          Directory(p.join(base, 'services')).existsSync());
  // The small CRUD scaffold already has a form page.
  final form = args.contains('--form') && (full || !crud);
  final formRoute = FormRoute(name, className, full: full);
  final controllerPath = full
      ? 'controllers/${name}_controller.dart'
      : '${name}_controller.dart';
  final controllerFile = File(p.join(base, controllerPath));
  final translator = Translator(
    controllerFile,
    fieldTexts(name, moduleTexts(name, className, title), fields),
  );
  if (args.contains('--offline')) installForOffline(plan);
  final plainController = full
      ? generateController(name, className)
      : generateSmallController(name, className, offline: offline);
  // As it will be written, to compare with the file that is there.
  final controllerSource = translator.translate({'': plainController})['']!;
  final pages = full
      ? ['index', 'show', 'create', 'edit']
      : ['index', 'show', 'form'];
  if (crud &&
      controllerFile.existsSync() &&
      controllerFile.readAsStringSync().replaceAll('\r\n', '\n') !=
          controllerSource &&
      pages.any(
        (page) =>
            !File(p.join(base, 'pages', '${name}_${page}_page.dart'))
                .existsSync(),
      )) {
    plan.say(
      'Kept existing module $name. Generate a CRUD scaffold under '
      'a different name, or adapt the CRUD pages to your existing controller '
      'and register them manually.',
    );
    return;
  }
  // A small module's form page needs the results of its controller. One from an
  // earlier version returns the values themselves.
  if (form &&
      !full &&
      controllerFile.existsSync() &&
      !File(p.join(base, 'pages', '${name}_form_page.dart')).existsSync() &&
      !returnsResults(controllerFile.readAsStringSync(), const [
        'show',
        'create',
        'updateRecord',
      ])) {
    plan.say(
      'Kept existing module $name. The form page needs show, create and '
      'updateRecord of ${controllerFile.path} to return Future<Result<...>>. '
      'Change them, then run the command again.',
    );
    return;
  }
  final routesPath = full ? '${name}_routes.dart' : '${name}_module.dart';
  String routesTemplate(String name, String className, bool crud) => full
      ? generateModuleRoutes(name, className, crud)
      : generateSmallModule(name, className, crud, offline: offline);
  final routesSource = routesTemplate(name, className, crud);
  final indexPath = p.join('pages', '${name}_index_page.dart');
  final routesFile = p.join(base, routesPath);
  if (crud &&
      FileSystemEntity.typeSync(p.join(base, indexPath), followLinks: false) ==
          FileSystemEntityType.notFound &&
      FileSystemEntity.typeSync(routesFile, followLinks: false) !=
          FileSystemEntityType.notFound &&
      !writeModuleFile(
        plan,
        routesFile,
        routesSource,
        replaceExact: routesTemplate(name, className, false),
      )) {
    plan.say(
      'Skipped CRUD scaffolding for $name because the CLI could not verify '
      'the existing route helpers. The new index needs '
      '${className}Routes.create (a static String), show(int id) and '
      'edit(int id) (static methods returning String). Generate a CRUD '
      'scaffold under a different name, then adapt its index to your '
      'route helpers and register its routes manually.',
    );
    return;
  }
  final pubspecSource = plan.readIfExists('pubspec.yaml');
  final pubspecDoc = parseModulePubspec(pubspecSource);
  final appName = pubspecDoc?['name'];
  final libImport =
      appName is String && RegExp(r'^[a-z_][a-z0-9_]*$').hasMatch(appName)
      ? 'package:$appName'
      : '../../../lib';
  final testImportBase = '$libImport/app/modules/$name';

  final indexTemplate = full ? generateIndexPage : generateSmallIndexPage;
  final sources = {
    if (full) ...{
      '${name}_module.dart': generateModuleFactory(name, className),
      routesPath: routesSource,
      'models/${name}_model.dart': generateModel(className),
      'data/${name}_remote_data_source.dart': generateRemoteDataSource(
        name,
        className,
      ),
      'data/${name}_repository.dart': generateRepository(name, className),
      'services/${name}_service.dart': generateService(name, className),
      controllerPath: plainController,
      if (form) ...{
        'controllers/${name}_form_controller.dart': generateFormController(
          className,
        ),
        'pages/${name}_form_page.dart': generateFormPage(
          name,
          className,
          title,
        ),
      },
      if (crud) ...{
        'pages/${name}_show_page.dart': generateShowPage(
          name,
          className,
          title,
        ),
        'pages/${name}_create_page.dart': generateCreatePage(
          name,
          className,
          title,
        ),
        'pages/${name}_edit_page.dart': generateEditPage(
          name,
          className,
          title,
        ),
      },
    } else ...{
      routesPath: routesSource,
      '${name}_model.dart': offline
          ? offlineModel(className)
          : generateModel(className),
      '${name}_repository.dart': offline
          ? offlineRepository(name, className)
          : generateSmallRepository(name, className),
      controllerPath: plainController,
      if (crud || form)
        'pages/${name}_form_page.dart': withIds(
          offline,
          generateSmallFormPage(name, className, title, offline: offline),
        ),
      if (crud)
        'pages/${name}_show_page.dart': withIds(
          offline,
          generateSmallImports(name, generateShowPage(name, className, title)),
        ),
    },
    indexPath: offline
        ? offlineIndexPage(name, className, title)
        : indexTemplate(name, className, title, crud, form),
  };
  final plain = {
    for (final MapEntry(:key, :value) in sources.entries)
      key: withFields(value, fields),
  };
  // A rerun that adds no file keeps the module, so also its language files.
  if (sources.keys.any((path) => !File(p.join(base, path)).existsSync())) {
    translator.addTextsOf(plan, plain);
  }
  final files = translator.translate(plain);
  final testBase = p.join('test', 'modules', name);
  if (offline) addOfflineTable(plan, name, fields);
  // The test of an offline module opens the database of that file.
  if (!offline || plan.exists(p.join('lib', 'database', 'schema.dart'))) {
    writeModuleFile(
      plan,
      p.join(testBase, '${name}_controller_test.dart'),
      offline
          ? withFields(
              offlineControllerTest(name, className, libImport),
              fields,
            )
          : generateControllerTest(name, className, testImportBase),
    );
  }
  if (form && full) {
    writeModuleFile(
      plan,
      p.join(testBase, '${name}_form_controller_test.dart'),
      generateFormControllerTest(name, className, testImportBase),
    );
  }
  final kept = <String>{};
  for (final entry in files.entries) {
    final path = p.join(base, entry.key);
    final wireForm = form && entry.key == indexPath;
    if (!writeModuleFile(
      plan,
      path,
      entry.value,
      replaceExact: wireForm
          ? translator.translate({
              '': indexTemplate(name, className, title, crud, false),
            })['']
          : null,
    )) {
      kept.add(entry.key);
      if (wireForm) {
        plan.say(
          'If the form is not already linked, add an Open form button to '
          'AppBar.actions in $path and use this as its onPressed callback, '
          'with Nimvello imported from package:nimvello/nimvello.dart:\n'
          "() => Nimvello.nav.to<void>('${formRoute.path}')",
        );
      }
    }
  }
  if (crud) {
    ensureCrudUiDependency(plan, pubspecSource, pubspecDoc);
    wireCrudRoutes(
      plan,
      name,
      className,
      title,
      full: full,
      textIds: offline,
      retainedSource: kept.isNotEmpty,
    );
  }
  if (form) {
    // The route builds the page, and in a small module its controller.
    wireFormRoute(
      plan,
      formRoute,
      compatible:
          !kept.contains('pages/${name}_form_page.dart') &&
          (full || !kept.contains(routesPath)),
    );
  }
  addToModuleMap(plan, name, '/$name');
  plan.say('Created ${crud ? 'CRUD ' : ''}module: $name');
  if (args.contains('--offline')) plan.say(offlineServerContract(name));
}

/// The fields among the arguments of `make:module`, or only `name`.
List<ModuleField> moduleFields(List<String> args, String base) {
  final written = args.skip(1).where((arg) => !arg.startsWith('--'));
  if (written.isEmpty) return const [ModuleField('name')];
  if (args.contains('--full') ||
      !(args.contains('--crud') || args.contains('--offline'))) {
    fail('Fields need --crud or --offline, without --full.');
  }
  if (Directory(base).existsSync()) {
    fail(
      '$base already exists, and make:module does not change its files. Add '
      'the fields by hand.',
    );
  }
  try {
    return parseFields(written, offline: args.contains('--offline'));
  } on FormatException catch (error) {
    fail(error.message);
  }
}

/// Whether [source] declares each of [methods] to return a `Future<Result>`.
bool returnsResults(String source, List<String> methods) => methods.every(
  (method) =>
      RegExp('Future<\\s*Result\\s*<[^;{}()]*>\\s*>\\s+$method\\s*\\(')
          .hasMatch(source),
);

/// Installs the packages that an offline module uses, if the app lacks them.
void installForOffline(ProjectPlan plan) {
  final pubspec = plan.read('pubspec.yaml');
  final missing = [
    for (final package in ['nimvello_db', 'nimvello_offline'])
      if (!pubspecDeclaresDependency(pubspec, package)) package,
  ];
  for (final package in missing) {
    planInstall(plan, [
      package,
      if (package != missing.last) '--no-pub-get',
    ], notes: false);
  }
}

/// Writes the migration that creates the table of the offline module [name].
void addOfflineTable(ProjectPlan plan, String name, List<ModuleField> fields) {
  final migration = 'create_$name';
  final path = p.join(
    'lib',
    'database',
    'migrations',
    '${migration}_migration.dart',
  );
  if (plan.exists(path)) {
    final schema = plan.readIfExists(p.join('lib', 'database', 'schema.dart'));
    if (!schema.contains("'$name'")) {
      plan.say(
        'Kept existing $path. It has to create the table $name with '
        'the columns id TEXT PRIMARY KEY, ${tableColumns(fields)}. '
        'Add \'$name\' to '
        'clearOnLogout, so that the next user does not see the records.',
      );
    }
    return;
  }
  final version = nextAppMigrationVersion();
  plan
    ..write(path, generateOfflineMigration(migration, version, name, fields))
    ..say('Created $path');
  registerMigration(plan, migration, version, table: name);
}

/// The ids of an offline module are texts, because the app makes them.
String withIds(bool text, String source) =>
    text ? source.replaceAll(RegExp(r'\bint(?=\??\s+id\b)'), 'String') : source;

void ensureCrudUiDependency(ProjectPlan plan, String source, YamlMap? doc) {
  const name = 'nimvello_flutter_ui';
  if (doc?['dependencies'] case final Map dependencies) {
    if (dependencies.containsKey(name)) return;
    final devDependencies = doc?['dev_dependencies'];
    if (dependencies.containsKey('nimvello') &&
        !(devDependencies is Map && devDependencies.containsKey(name))) {
      final constraint = siblingConstraint(
        source,
        name,
        nimvelloPackageConstraint,
      );
      final updated = addDependencyToPubspec(source, name, constraint);
      if (parseModulePubspec(updated)?['dependencies'] case {name: _}) {
        plan
          ..write('pubspec.yaml', updated)
          ..say('Added $name to pubspec.yaml. Run flutter pub get.');
        return;
      }
    }
  }
  plan.say(
    'Declare $name under dependencies in pubspec.yaml and run '
    'flutter pub get. Use the same path or Git source as nimvello if applicable.',
  );
}
