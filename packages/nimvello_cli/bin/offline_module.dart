/// The files of `make:module <name> --offline` that differ from those of an
/// online module.
library;

/// What the server of `make:module <name> --offline` has to do. It restates
/// `OfflineFirstRepository` and `Outbox` of `nimvello_offline`.
String offlineServerContract(String name) =>
    '''

Server contract (paths are relative to API_BASE_URL):
- GET /$name answers all of the user's records, as a list or {"data": [...]}.
  Do not paginate: the app deletes its records that the answer leaves out,
  except those with a change that still waits.
- POST /$name creates a record. The app makes its id, a UUID, and sends it in
  the body. Keep that id. PUT and DELETE /$name/{id} change and delete it.
- Every write has an Idempotency-Key header. Remember the key per user with your
  answer, and answer a repeat with it without applying the write again. While
  the first one still runs, answer 429.
- After a 408, 429, or 5xx the app tries again. A 401 follows your auth setup.
  Another 4xx, or "success": false, refuses the write: the app keeps it as
  failed and doesn't send it again. The list page marks the record as not saved
  until the user retries or discards the change.
- For a web app on another origin (CORS), allow GET, POST, PUT, DELETE and the
  headers Authorization, Content-Type, and Idempotency-Key.\nDetails: `nimvello docs offline`.''';

String offlineModel(String className) =>
    '''class ${className}Model {
  final String id;
  final String name;

  const ${className}Model({required this.id, required this.name});

  factory ${className}Model.fromJson(Map<String, dynamic> json) {
    return ${className}Model(
      id: json['id'].toString(),
      name: json['name']?.toString() ?? '',
    );
  }

  /// The columns of the table, and what the server receives.
  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'name': name,
    };
  }
}
''';

String offlineRepository(String name, String className) =>
    '''import 'package:nimvello_db/nimvello_db.dart';
import 'package:nimvello_offline/nimvello_offline.dart';

import '${name}_model.dart';

/// Reads and writes the records on this device, and sends the writes to the
/// server when there is a connection.
class ${className}Repository extends OfflineFirstRepository<${className}Model, String> {
  ${className}Repository()
    : super(
        table: NimvelloDb.table(
          table: '$name',
          fromMap: ${className}Model.fromJson,
          toMap: (item) => item.toJson(),
        ),
        endpoint: '/$name',
      );
}
''';

String offlineIndexPage(String name, String className, String title) =>
    '''import 'package:material_ui/material_ui.dart';
import 'package:nimvello/nimvello.dart' show ConfirmationRequest, Nimvello;
import 'package:nimvello_flutter_ui/nimvello_flutter_ui.dart'
    show DesignTokens, ResponsiveDataColumn, ResponsiveDataTable;
import 'package:nimvello_offline/nimvello_offline.dart' show OutboxEntry;

import '../${name}_controller.dart';
import '../${name}_model.dart';
import '../${name}_module.dart';

class ${className}IndexPage extends StatefulWidget {
  final ${className}Controller controller;

  const ${className}IndexPage({required this.controller, super.key});

  @override
  State<${className}IndexPage> createState() => _${className}IndexPageState();
}

class _${className}IndexPageState extends State<${className}IndexPage> {
  late final Stream<List<${className}Model>> _items;
  late final Stream<Map<String, OutboxEntry>> _refused;

  @override
  void initState() {
    super.initState();
    _items = widget.controller.watch();
    _refused = widget.controller.watchRefused();
    widget.controller.reportRefused();
    widget.controller.pull();
  }

  void _refresh() {
    if (!widget.controller.loading.value) widget.controller.pull();
  }

  void _open(String route) => Nimvello.nav.to<void>(route);

  Future<void> _delete(String id) async {
    final confirmed = await Nimvello.feedback.confirm(
      ConfirmationRequest(
        title: 'Delete',
        message: 'Delete this record?',
        confirmLabel: 'Delete',
        cancelLabel: 'Cancel',
        destructive: true,
      ),
    );
    if (confirmed) await widget.controller.destroy(id);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tableTheme = theme.extension<DesignTokens>() == null
        ? theme.copyWith(extensions: [
            ...theme.extensions.values,
            theme.brightness == Brightness.dark ? DesignTokens.dark : DesignTokens.light,
          ])
        : theme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('$title'),
        actions: <Widget>[
          IconButton(tooltip: 'Refresh', onPressed: _refresh, icon: const Icon(Icons.refresh)),
          IconButton(
            tooltip: 'Create',
            onPressed: () => _open(${className}Routes.create),
            icon: const Icon(Icons.add),
          ),
        ],
      ),
      body: StreamBuilder<Map<String, OutboxEntry>>(
        stream: _refused,
        builder: (context, refusedSnapshot) => StreamBuilder<List<${className}Model>>(
          stream: _items,
          builder: (context, snapshot) {
            final refused = refusedSnapshot.data ?? const <String, OutboxEntry>{};
            final rows = snapshot.data ?? const <${className}Model>[];
            final table = ResponsiveDataTable<${className}Model>(
              rows: rows,
              columns: [
              ResponsiveDataColumn(
                id: 'name',
                label: 'Name',
                cell: (item) => Text(item.name.isEmpty ? 'Untitled' : item.name),
              ),
              ],
              loading: !snapshot.hasData,
              empty: const Text('No records found.'),
              rowLabel: (item) => item.name,
              // The edit page of a refused record shows why, instead of a form.
              onRowTap: (item) => _open(
                refused.containsKey(item.id)
                    ? ${className}Routes.edit(item.id)
                    : ${className}Routes.show(item.id),
              ),
              rowActions: (item) {
                if (refused.containsKey(item.id)) {
                  return TextButton.icon(
                    onPressed: () => _open(${className}Routes.edit(item.id)),
                    icon: const Icon(Icons.error_outline),
                    label: const Text('Not saved'),
                  );
                }
                return Wrap(
                  spacing: 4,
                  children: <Widget>[
                    IconButton(
                      tooltip: 'Edit',
                      onPressed: () => _open(${className}Routes.edit(item.id)),
                      icon: const Icon(Icons.edit),
                    ),
                    IconButton(
                      tooltip: 'Delete',
                      onPressed: () => _delete(item.id),
                      icon: const Icon(Icons.delete_outline),
                    ),
                  ],
                );
              },
            );
            final listed = {for (final item in rows) item.id};
            return SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  // A refused delete has no row any more.
                  if (snapshot.hasData)
                    for (final MapEntry(key: id, value: entry) in refused.entries)
                      if (!listed.contains(id))
                        ListTile(
                          leading: const Icon(Icons.error_outline),
                          title: const Text('Not saved'),
                          subtitle: Text(entry.failure!.message),
                          onTap: () => _open(${className}Routes.edit(id)),
                        ),
                  Theme(data: tableTheme, child: table),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
''';

/// [libImport] is the import path of the app's `lib/`.
String offlineControllerTest(String name, String className, String libImport) =>
    '''import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello/nimvello.dart';
import 'package:nimvello_db/nimvello_db.dart';
import 'package:nimvello_offline/nimvello_offline.dart';
import '$libImport/app/modules/$name/${name}_module.dart';
import '$libImport/database/schema.dart';

void main() {
  setUp(
    () => Nimvello.testBoot(
      plugins: [
        NimvelloDbPlugin.inMemory(appSchema),
        NimvelloOfflinePlugin(source: ToggleConnectivitySource(online: false)),
      ],
    ),
  );
  tearDown(Nimvello.reset);

  test('a record made offline is in the list and waits for the server', () async {
    final controller = ${className}Module.controller();

    await controller.create({'name': 'First'});

    expect((await controller.watch().first).single.name, 'First');
    final waiting = await NimvelloOffline.outbox.entries();
    expect(waiting.single.op.path, '/$name');
    controller.onClose();
  });
}
''';
