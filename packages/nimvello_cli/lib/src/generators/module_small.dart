import 'module_full.dart';
import 'module_pages.dart';

/// The ids of an offline module are texts, because the app makes them.
String withIds(bool text, String source) =>
    text ? source.replaceAll(RegExp(r'\bint(?=\??\s+id\b)'), 'String') : source;

String generateSmallModule(
  String name,
  String className,
  bool crud, {
  bool offline = false,
}) =>
    '''import '${name}_controller.dart';
import '${name}_repository.dart';

class ${className}Module {
  const ${className}Module._();

  static ${className}Controller controller() =>
      ${className}Controller(${offline ? '' : 'const '}${className}Repository());
}

${withIds(offline, generateModuleRoutes(name, className, crud))}''';

String generateSmallRepository(String name, String className) =>
    '''import 'package:nimvello/nimvello.dart';

import '${name}_model.dart';

class ${className}Repository extends ApiRepository<${className}Model, int> {
  const ${className}Repository() : super('/$name', ${className}Model.fromJson);
}
''';

String generateSmallController(
  String name,
  String className, {
  bool offline = false,
}) => withIds(offline, '''import 'package:nimvello/nimvello.dart';
${offline ? "import 'package:nimvello_offline/nimvello_offline.dart';\n" : ''}
import '${name}_model.dart';
import '${name}_repository.dart';

class ${className}Controller extends NimvelloFormController {
  final ${className}Repository repository;

  ${className}Controller(this.repository);
${offline ? '''

  /// The records on this device, again after every change.
  Stream<List<${className}Model>> watch() => repository.watchAll();

  /// Sends the changes that wait, and brings the server's records.
  Future<Result<void>> pull() => run(repository.pull);

  /// The refused change of each record that has one, by the record's id.
  Stream<Map<String, OutboxEntry>> watchRefused() => repository.watchRefused();

  /// Says that the server refused a change, once for each. The change stays
  /// until the user retries or discards it.
  void reportRefused() {
    listenStream(watchRefused(), (refused) {
      for (final entry in refused.values) {
        if (!repository.outbox.markReported(entry.id)) continue;
        Nimvello.feedback.error(entry.failure!.message);
      }
    });
  }

  Future<Result<void>> retry(OutboxEntry entry) {
    return run(() => repository.outbox.retry(entry.id));
  }

  /// Gives up on the refused change of a record, and on those made after it.
  Future<Result<void>> discard(String id) => run(() => repository.discard(id));
''' : '''

  Future<Result<List<${className}Model>>> load() => run(repository.index);
'''}
  Future<Result<${className}Model>> show(int id) {
    return run(() => repository.show(id)${offline ? ', reportError: false' : ''});
  }

  Future<Result<${className}Model>> create(Map<String, dynamic> data) {
    return run(
      () => repository.store(data),
      successMessage: '$className created',
    );
  }

  Future<Result<${className}Model>> updateRecord(int id, Map<String, dynamic> data) {
    return run(
      () => repository.update(id, data),
      successMessage: '$className updated',
    );
  }

  Future<Result<void>> destroy(int id) {
    return run(
      () => repository.destroy(id),
      successMessage: '$className deleted',
    );
  }
}
''');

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
}) =>
    '''import 'package:material_ui/material_ui.dart';
import 'package:nimvello/nimvello.dart'
    show ${offline ? 'ConfirmationRequest, ' : ''}Failed, Nimvello, NimvelloFailureMessage, Obx, Result, Success;
${offline ? "import 'package:nimvello_offline/nimvello_offline.dart' show OutboxEntry;\n" : ''}
import '../${name}_controller.dart';
import '../${name}_model.dart';
import '../${name}_module.dart';

/// Creates a record, or edits the one with [id].
class ${className}FormPage extends StatefulWidget {
  final ${className}Controller controller;
  final int? id;

  const ${className}FormPage({required this.controller, this.id, super.key});

  @override
  State<${className}FormPage> createState() => _${className}FormPageState();
}

class _${className}FormPageState extends State<${className}FormPage> {
  final _data = <String, dynamic>{};
  Future<Result<${className}Model>>? _item;${offline ? '''

  late final Stream<Map<String, OutboxEntry>> _refused;''' : ''}

  @override
  void initState() {
    super.initState();${offline ? '''

    _refused = widget.controller.watchRefused();''' : ''}
    final id = widget.id;
    if (id != null) _item = widget.controller.show(id);
  }

  Future<void> _save(${className}Model? item) async {
    final controller = widget.controller;
    if (controller.loading.value) return;
    if (!controller.validateForm()) return;
    controller.formKey.currentState!.save();
    final id = widget.id;
    final data = <String, dynamic>{...?item?.toJson(), ..._data};
    final saved = id == null
        ? await controller.create(data)
        : await controller.updateRecord(id, data);
    if (saved is Failed || !mounted) return;
    final route = ModalRoute.of(context);
    if (route == null || !route.isCurrent) return;
    if (route.canPop) {
      Nimvello.nav.back<void>();
    } else {
      Nimvello.nav.off<void>(${className}Routes.index);
    }
  }
${offline ? '''

  void _leave() {
    final route = ModalRoute.of(context);
    if (route == null || !route.isCurrent) return;
    if (route.canPop) {
      Nimvello.nav.back<void>();
    } else {
      Nimvello.nav.off<void>(${className}Routes.index);
    }
  }

  Future<void> _retry(OutboxEntry entry) async {
    await widget.controller.retry(entry);
    if (mounted) _leave();
  }

  Future<void> _discard(String id) async {
    final confirmed = await Nimvello.feedback.confirm(
      ConfirmationRequest(
        title: 'Discard',
        message: 'Discard the changes that are not saved?',
        confirmLabel: 'Discard',
        cancelLabel: 'Cancel',
        destructive: true,
      ),
    );
    if (!confirmed || !mounted) return;
    await widget.controller.discard(id);
    if (mounted) _leave();
  }

  /// Why the server refused the change, and what the user can do about it.
  Widget _notSaved(String id, OutboxEntry entry) {
    final failure = entry.failure!;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: <Widget>[
        Text('Not saved', style: Theme.of(context).textTheme.titleLarge),
        Text(failure.message),
        for (final MapEntry(key: field, value: messages) in failure.errors.entries)
          Text('\$field: \${messages.join(' ')}'),
        const SizedBox(height: 16),
        OverflowBar(
          spacing: 8,
          children: <Widget>[
            TextButton(onPressed: () => _discard(id), child: const Text('Discard')),
            FilledButton(onPressed: () => _retry(entry), child: const Text('Retry')),
          ],
        ),
      ],
    );
  }

  /// [form], unless the server refused a change of the record: a later save
  /// would wait behind that change for ever.
  Widget _unlessRefused(Widget form) {
    final id = widget.id;
    if (id == null) return form;
    return StreamBuilder<Map<String, OutboxEntry>>(
      stream: _refused,
      builder: (context, snapshot) {
        final entry = snapshot.data?[id];
        return entry == null ? form : _notSaved(id, entry);
      },
    );
  }
''' : ''}
  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final editing = widget.id != null;
    return Scaffold(
      appBar: AppBar(title: Text(editing ? 'Edit $title' : 'Create $title')),
      body: ${offline ? '_unlessRefused(' : ''}FutureBuilder<Result<${className}Model>>(
        future: _item,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          final ${className}Model? item;
          switch (snapshot.data) {
            case Failed(:final failure):
              return Center(child: Text(failure.message));
            case Success(:final value):
              item = value;
            case null:
              item = null;
          }
          return Form(
            key: controller.formKey,
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: <Widget>[
                TextFormField(
                  initialValue: item?.name,
                  decoration: const InputDecoration(labelText: 'Name'),
                  validator: controller.rules('name', 'required|max:255'),
                  onSaved: (value) => _data['name'] = value?.trim(),
                ),
                const SizedBox(height: 16),
                Obx(() => FilledButton(
                  onPressed: controller.loading.value ? null : () => _save(item),
                  child: const Text('Save'),
                )),
              ],
            ),
          );
        },
      )${offline ? ')' : ''},
    );
  }
}
''';
