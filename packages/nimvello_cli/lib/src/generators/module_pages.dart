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
) {
  if (!crud) {
    return r'''import 'package:material_ui/material_ui.dart';
import 'package:nimvello/nimvello.dart'
    show Failed, NimvelloFailureMessage, Result, Success;

import '../controllers/{{name}}_controller.dart';
import '../models/{{name}}_model.dart';

class {{className}}IndexPage extends StatefulWidget {
  final {{className}}Controller controller;

  const {{className}}IndexPage({required this.controller, super.key});

  @override
  State<{{className}}IndexPage> createState() => _{{className}}IndexPageState();
}

class _{{className}}IndexPageState extends State<{{className}}IndexPage> {
  late Future<Result<List<{{className}}Model>>> _items;

  @override
  void initState() {
    super.initState();
    _items = widget.controller.load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('{{title}}')),
      body: FutureBuilder<Result<List<{{className}}Model>>>(
        future: _items,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          final List<{{className}}Model> items;
          switch (snapshot.requireData) {
            case Failed(:final failure):
              return Center(child: Text(failure.message));
            case Success(:final value):
              items = value;
          }
          if (items.isEmpty) return const Center(child: Text('No records found.'));
          return ListView.separated(
            itemCount: items.length,
            separatorBuilder: (_, _) => const Divider(height: 1),
            itemBuilder: (context, index) {
              final item = items[index];
              return ListTile(title: Text(item.name.isEmpty ? 'Untitled' : item.name));
            },
          );
        },
      ),
    );
  }
}
'''
        .replaceAll('{{name}}', name)
        .replaceAll('{{className}}', className)
        .replaceAll('{{title}}', title);
  }

  return r'''import 'package:material_ui/material_ui.dart';
import 'package:nimvello/nimvello.dart'
    show
        ConfirmationRequest,
        Failed,
        Nimvello,
        NimvelloFailureMessage,
        Obx,
        Result,
        Success;
import 'package:nimvello_flutter_ui/nimvello_flutter_ui.dart'
    show DesignTokens, ResponsiveDataColumn, ResponsiveDataTable;

import '../controllers/{{name}}_controller.dart';
import '../models/{{name}}_model.dart';
import '../{{name}}_routes.dart';

class {{className}}IndexPage extends StatefulWidget {
  final {{className}}Controller controller;

  const {{className}}IndexPage({required this.controller, super.key});

  @override
  State<{{className}}IndexPage> createState() => _{{className}}IndexPageState();
}

class _{{className}}IndexPageState extends State<{{className}}IndexPage> {
  late Future<Result<List<{{className}}Model>>> _items;

  @override
  void initState() {
    super.initState();
    _items = widget.controller.load();
  }

  void _refresh() {
    if (widget.controller.loading.value) return;
    setState(() {
      _items = widget.controller.load();
    });
  }

  Future<void> _open(String route) async {
    if (widget.controller.loading.value) return;
    await Nimvello.nav.to<void>(route);
    if (mounted) _refresh();
  }

  Future<void> _delete(int id) async {
    final confirmed = await Nimvello.feedback.confirm(
      ConfirmationRequest(
        title: 'Delete',
        message: 'Delete this record?',
        confirmLabel: 'Delete',
        cancelLabel: 'Cancel',
        destructive: true,
      ),
    );
    if (!confirmed || !mounted || widget.controller.loading.value) return;
    final deleted = await widget.controller.destroy(id);
    if (deleted is Success && mounted) _refresh();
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
        title: const Text('{{title}}'),
        actions: <Widget>[
          IconButton(tooltip: 'Refresh', onPressed: _refresh, icon: const Icon(Icons.refresh)),
          Obx(() => IconButton(
            tooltip: 'Create',
            onPressed: widget.controller.loading.value
                ? null
                : () => _open({{className}}Routes.create),
            icon: const Icon(Icons.add),
          )),
        ],
      ),
      body: FutureBuilder<Result<List<{{className}}Model>>>(
        future: _items,
        builder: (context, snapshot) {
          final waiting = snapshot.connectionState == ConnectionState.waiting;
          final error = switch (snapshot.data) {
            Failed(:final failure) when !waiting => failure.message,
            _ => null,
          };
          final table = ResponsiveDataTable<{{className}}Model>(
            rows: switch (snapshot.data) {
              Success(:final value) => value,
              _ => const [],
            },
            columns: [
              ResponsiveDataColumn(
                id: 'name',
                label: 'Name',
                cell: (item) => Text(item.name.isEmpty ? 'Untitled' : item.name),
              ),
              ResponsiveDataColumn(
                id: 'id',
                label: 'ID',
                numeric: true,
                cell: (item) => Text(item.id?.toString() ?? '—'),
              ),
            ],
            loading: waiting,
            error: error == null ? null : Text(error),
            empty: const Text('No records found.'),
            rowLabel: (item) => item.name,
            onRowTap: (item) {
              final id = item.id;
              if (id != null) _open({{className}}Routes.show(id));
            },
            rowActions: (item) {
              final id = item.id;
              if (id == null) return const SizedBox.shrink();
              return Wrap(
                spacing: 4,
                children: <Widget>[
                  IconButton(
                    tooltip: 'Edit',
                    onPressed: () => _open({{className}}Routes.edit(id)),
                    icon: const Icon(Icons.edit),
                  ),
                  IconButton(
                    tooltip: 'Delete',
                    onPressed: () => _delete(id),
                    icon: const Icon(Icons.delete_outline),
                  ),
                ],
              );
            },
          );
          return SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Theme(data: tableTheme, child: table),
          );
        },
      ),
    );
  }
}
'''
      .replaceAll('{{name}}', name)
      .replaceAll('{{className}}', className)
      .replaceAll('{{title}}', title);
}

String generateShowPage(String name, String className, String title) =>
    r'''import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:nimvello/nimvello.dart'
    show Failed, NimvelloFailureMessage, Result, Success;

import '../controllers/{{name}}_controller.dart';
import '../models/{{name}}_model.dart';

class {{className}}ShowPage extends StatefulWidget {
  final {{className}}Controller controller;
  final int id;

  const {{className}}ShowPage({required this.controller, required this.id, super.key});

  @override
  State<{{className}}ShowPage> createState() => _{{className}}ShowPageState();
}

class _{{className}}ShowPageState extends State<{{className}}ShowPage> {
  late final Future<Result<{{className}}Model>> _item;

  @override
  void initState() {
    super.initState();
    _item = widget.controller.show(widget.id);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('{{title}} details')),
      body: FutureBuilder<Result<{{className}}Model>>(
        future: _item,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          final {{className}}Model item;
          switch (snapshot.requireData) {
            case Failed(:final failure):
              return Center(child: Text(failure.message));
            case Success(:final value):
              item = value;
          }
          return ListView(
            padding: const EdgeInsets.all(16),
            children: <Widget>[
              Text(item.name.isEmpty ? 'Untitled' : item.name, style: Theme.of(context).textTheme.headlineSmall),
              const SizedBox(height: 16),
              SelectableText(const JsonEncoder.withIndent('  ').convert(item.toJson())),
            ],
          );
        },
      ),
    );
  }
}
'''
        .replaceAll('{{name}}', name)
        .replaceAll('{{className}}', className)
        .replaceAll('{{title}}', title);

String generateCreatePage(String name, String className, String title) =>
    r'''import 'package:material_ui/material_ui.dart';
import 'package:nimvello/nimvello.dart' show Failed, Nimvello, Obx;

import '../controllers/{{name}}_controller.dart';
import '../{{name}}_routes.dart';

class {{className}}CreatePage extends StatefulWidget {
  final {{className}}Controller controller;

  const {{className}}CreatePage({required this.controller, super.key});

  @override
  State<{{className}}CreatePage> createState() => _{{className}}CreatePageState();
}

class _{{className}}CreatePageState extends State<{{className}}CreatePage> {
  final _nameController = TextEditingController();

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (widget.controller.loading.value || !widget.controller.validateForm()) return;
    final created = await widget.controller.create(<String, dynamic>{
      'name': _nameController.text.trim(),
    });
    if (created is Failed || !mounted) return;
    final route = ModalRoute.of(context);
    if (route == null || !route.isCurrent) return;
    if (route.canPop) {
      Nimvello.nav.back<void>();
    } else {
      Nimvello.nav.off<void>({{className}}Routes.index);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Create {{title}}')),
      body: Form(
        key: widget.controller.formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: <Widget>[
            TextFormField(
              controller: _nameController,
              decoration: const InputDecoration(labelText: 'Name'),
              validator: widget.controller.rules('name', 'required'),
            ),
            const SizedBox(height: 16),
            Obx(() => FilledButton(
              onPressed: widget.controller.loading.value ? null : _save,
              child: const Text('Save'),
            )),
          ],
        ),
      ),
    );
  }
}
'''
        .replaceAll('{{name}}', name)
        .replaceAll('{{className}}', className)
        .replaceAll('{{title}}', title);

String generateEditPage(String name, String className, String title) =>
    r'''import 'package:material_ui/material_ui.dart';
import 'package:nimvello/nimvello.dart'
    show Failed, Nimvello, NimvelloFailureMessage, Obx, Result, Success;

import '../controllers/{{name}}_controller.dart';
import '../models/{{name}}_model.dart';
import '../{{name}}_routes.dart';

class {{className}}EditPage extends StatefulWidget {
  final {{className}}Controller controller;
  final int id;

  const {{className}}EditPage({required this.controller, required this.id, super.key});

  @override
  State<{{className}}EditPage> createState() => _{{className}}EditPageState();
}

class _{{className}}EditPageState extends State<{{className}}EditPage> {
  late final Future<Result<{{className}}Model>> _item;
  String? _name;

  @override
  void initState() {
    super.initState();
    _item = widget.controller.show(widget.id);
  }

  Future<void> _save({{className}}Model item) async {
    if (widget.controller.loading.value || !widget.controller.validateForm()) return;
    widget.controller.formKey.currentState?.save();
    final updated = await widget.controller.updateRecord(widget.id, <String, dynamic>{
      ...item.toJson(),
      'name': _name,
    });
    if (updated is Failed || !mounted) return;
    final route = ModalRoute.of(context);
    if (route == null || !route.isCurrent) return;
    if (route.canPop) {
      Nimvello.nav.back<void>();
    } else {
      Nimvello.nav.off<void>({{className}}Routes.index);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Edit {{title}}')),
      body: FutureBuilder<Result<{{className}}Model>>(
        future: _item,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          final {{className}}Model item;
          switch (snapshot.requireData) {
            case Failed(:final failure):
              return Center(child: Text(failure.message));
            case Success(:final value):
              item = value;
          }
          return Form(
            key: widget.controller.formKey,
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: <Widget>[
                TextFormField(
                  initialValue: item.name,
                  decoration: const InputDecoration(labelText: 'Name'),
                  validator: widget.controller.rules('name', 'required'),
                  onSaved: (value) => _name = value?.trim(),
                ),
                const SizedBox(height: 16),
                Obx(() => FilledButton(
                  onPressed: widget.controller.loading.value ? null : () => _save(item),
                  child: const Text('Save'),
                )),
              ],
            ),
          );
        },
      ),
    );
  }
}
'''
        .replaceAll('{{name}}', name)
        .replaceAll('{{className}}', className)
        .replaceAll('{{title}}', title);
