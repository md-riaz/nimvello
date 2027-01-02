import 'templates.g.dart';

String generateModuleFactory(String name, String className) =>
    moduleFullModuleDart.render({'name': name, 'className': className});

String generateModuleRoutes(String name, String className, bool crud) {
  final crudRoutes = crud
      ? r'''
  static String show(int id) => '$index/$id';
  static const create = '$index/create';
  static String edit(int id) => '$index/$id/edit';
'''
      : '';
  return '''class ${className}Routes {
  static const index = '/$name';
$crudRoutes}
''';
}

String generateModel(String className) =>
    moduleFullModelDart.render({'className': className});

String generateRemoteDataSource(String name, String className) =>
    moduleFullRemoteDataSourceDart.render({
      'name': name,
      'className': className,
    });

String generateRepository(String name, String className) =>
    moduleFullRepositoryDart.render({'name': name, 'className': className});

String generateService(String name, String className) =>
    moduleFullServiceDart.render({'name': name, 'className': className});

String generateController(String name, String className) =>
    moduleFullControllerDart.render({'name': name, 'className': className});

String generateControllerTest(
  String name,
  String className,
  String importBase,
) => moduleFullControllerTestDart.render({
  'name': name,
  'className': className,
  'importBase': importBase,
});

String generateFormController(String className) =>
    moduleFullFormControllerDart.render({'className': className});

String generateFormPage(String name, String className, String title) =>
    moduleFullFormPageDart.render({
      'name': name,
      'className': className,
      'title': title,
    });

String generateFormControllerTest(
  String name,
  String className,
  String importBase,
) => moduleFullFormControllerTestDart.render({
  'name': name,
  'className': className,
  'importBase': importBase,
});
