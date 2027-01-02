String generateModuleFactory(String name, String className) =>
    '''import 'controllers/${name}_controller.dart';
import 'data/${name}_remote_data_source.dart';
import 'data/${name}_repository.dart';
import 'services/${name}_service.dart';

class ${className}Module {
  const ${className}Module._();

  static ${className}Controller controller() {
    final dataSource = const ${className}RemoteDataSource();
    final repository = ${className}Repository(dataSource);
    final service = ${className}Service(repository);
    return ${className}Controller(service);
  }
}
''';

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
    r'''class {{className}}Model {
  final int? id;
  final String name;
  final Map<String, dynamic> attributes;

  const {{className}}Model({
    this.id,
    required this.name,
    this.attributes = const <String, dynamic>{},
  });

  factory {{className}}Model.fromJson(Map<String, dynamic> json) {
    return {{className}}Model(
      id: _toInt(json['id']),
      name: json['name']?.toString() ?? '',
      attributes: Map<String, dynamic>.unmodifiable(json),
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      ...attributes,
      'id': id,
      'name': name,
    };
  }

  static int? _toInt(Object? value) {
    if (value == null) return null;
    if (value is int) return value;
    return int.tryParse(value.toString());
  }
}
'''
        .replaceAll('{{className}}', className);

String generateRemoteDataSource(String name, String className) =>
    r'''import 'package:nimvello/nimvello.dart';

import '../models/{{name}}_model.dart';

class {{className}}RemoteDataSource implements RemoteDataSource<{{className}}Model, int> {
  final String endpoint;

  const {{className}}RemoteDataSource({this.endpoint = '/{{name}}'});

  @override
  Future<List<{{className}}Model>> index() async {
    final response = await Nimvello.api.get<List<{{className}}Model>>(
      endpoint,
      parser: (value) {
        final data = _unwrapData(value);
        final items = data is List ? data : const <Object?>[];
        return items.map(_modelFromJson).toList(growable: false);
      },
    );
    return response.data ?? <{{className}}Model>[];
  }

  @override
  Future<{{className}}Model> show(int id) async {
    final response = await Nimvello.api.get<{{className}}Model>(
      '$endpoint/$id',
      parser: _modelFromJson,
    );
    return response.data ?? {{className}}Model.fromJson(const <String, dynamic>{});
  }

  @override
  Future<{{className}}Model> store(Map<String, dynamic> data) async {
    final response = await Nimvello.api.post<{{className}}Model>(
      endpoint,
      data: data,
      parser: _modelFromJson,
    );
    return response.data ?? {{className}}Model.fromJson(data);
  }

  @override
  Future<{{className}}Model> update(int id, Map<String, dynamic> data) async {
    final response = await Nimvello.api.put<{{className}}Model>(
      '$endpoint/$id',
      data: data,
      parser: _modelFromJson,
    );
    return response.data ?? {{className}}Model.fromJson(<String, dynamic>{...data, 'id': id});
  }

  @override
  Future<void> destroy(int id) async {
    await Nimvello.api.delete<Object?>('$endpoint/$id');
  }

  Object? _unwrapData(Object? value) {
    if (value is Map && value.containsKey('data')) return value['data'];
    return value;
  }

  {{className}}Model _modelFromJson(Object? value) {
    final data = _unwrapData(value);
    if (data is Map) {
      return {{className}}Model.fromJson(Map<String, dynamic>.from(data));
    }
    return {{className}}Model.fromJson(const <String, dynamic>{});
  }
}
'''
        .replaceAll('{{name}}', name)
        .replaceAll('{{className}}', className);

String generateRepository(String name, String className) =>
    '''import 'package:nimvello/nimvello.dart';

import '../models/${name}_model.dart';

class ${className}Repository implements Repository<${className}Model, int> {
  final RemoteDataSource<${className}Model, int> remoteDataSource;

  const ${className}Repository(this.remoteDataSource);

  @override
  Future<List<${className}Model>> index() => remoteDataSource.index();

  @override
  Future<${className}Model> show(int id) => remoteDataSource.show(id);

  @override
  Future<${className}Model> store(Map<String, dynamic> data) => remoteDataSource.store(data);

  @override
  Future<${className}Model> update(int id, Map<String, dynamic> data) => remoteDataSource.update(id, data);

  @override
  Future<void> destroy(int id) => remoteDataSource.destroy(id);
}
''';

String generateService(String name, String className) =>
    '''import '../data/${name}_repository.dart';
import '../models/${name}_model.dart';

class ${className}Service {
  final ${className}Repository repository;

  const ${className}Service(this.repository);

  Future<List<${className}Model>> index() => repository.index();
  Future<${className}Model> show(int id) => repository.show(id);
  Future<${className}Model> store(Map<String, dynamic> data) => repository.store(data);
  Future<${className}Model> update(int id, Map<String, dynamic> data) => repository.update(id, data);
  Future<void> destroy(int id) => repository.destroy(id);
}
''';

String generateController(String name, String className) =>
    r'''import 'package:nimvello/nimvello.dart';

import '../models/{{name}}_model.dart';
import '../services/{{name}}_service.dart';

class {{className}}Controller extends NimvelloFormController {
  final {{className}}Service service;

  {{className}}Controller(this.service);

  Future<Result<List<{{className}}Model>>> load() => run(service.index);

  Future<Result<{{className}}Model>> show(int id) {
    return run(() => service.show(id));
  }

  Future<Result<{{className}}Model>> create(Map<String, dynamic> data) {
    return run(
      () => service.store(data),
      successMessage: '{{className}} created',
    );
  }

  Future<Result<{{className}}Model>> updateRecord(int id, Map<String, dynamic> data) {
    return run(
      () => service.update(id, data),
      successMessage: '{{className}} updated',
    );
  }

  Future<Result<void>> destroy(int id) {
    return run(
      () => service.destroy(id),
      successMessage: '{{className}} deleted',
    );
  }
}
'''
        .replaceAll('{{name}}', name)
        .replaceAll('{{className}}', className);

String generateControllerTest(
  String name,
  String className,
  String importBase,
) =>
    '''
import 'package:flutter_test/flutter_test.dart';

import '$importBase/${name}_module.dart';

void main() {
  test('$className controller starts idle without an error', () {
    final controller = ${className}Module.controller();

    expect(controller.loading.value, isFalse);
    expect(controller.failure, isNull);
    controller.onClose();
  });
}
''';

String generateFormController(String className) =>
    '''import 'package:nimvello/nimvello.dart';

class ${className}FormController extends NimvelloFormController {
  bool validate(String name) {
    final error = const NimvelloValidator().required(name);
    setErrors(error == null ? {} : {'name': [error]});
    return error == null;
  }
}
''';

String generateFormPage(String name, String className, String title) =>
    '''import 'package:material_ui/material_ui.dart';
import 'package:nimvello/nimvello.dart' show Obx;
import '../controllers/${name}_form_controller.dart';

class ${className}FormPage extends StatefulWidget {
  const ${className}FormPage({super.key});
  @override
  State<${className}FormPage> createState() => _${className}FormPageState();
}

class _${className}FormPageState extends State<${className}FormPage> {
  final controller = ${className}FormController();
  final name = TextEditingController();

  @override
  void dispose() {
    name.dispose();
    controller.onClose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('$title form')),
    body: SingleChildScrollView(child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(children: [
        Obx(() => TextField(controller: name, decoration: InputDecoration(
          labelText: 'Name', errorText: controller.firstError('name'),
        ))),
        FilledButton(onPressed: () => controller.validate(name.text), child: const Text('Validate')),
      ]),
    )),
  );
}
''';

String generateFormControllerTest(
  String name,
  String className,
  String importBase,
) =>
    '''import 'package:flutter_test/flutter_test.dart';
import '$importBase/controllers/${name}_form_controller.dart';

void main() {
  test('validates the name field', () {
    final controller = ${className}FormController();
    expect(controller.validate('  '), isFalse);
    expect(controller.firstError('name'), isNotNull);
    expect(controller.validate('Example'), isTrue);
    expect(controller.firstError('name'), isNull);
    controller.onClose();
  });
}
''';
