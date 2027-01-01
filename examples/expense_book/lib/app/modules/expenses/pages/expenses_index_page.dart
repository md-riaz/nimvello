import 'package:material_ui/material_ui.dart';
import 'package:nimvello/nimvello.dart'
    show ConfirmationRequest, Nimvello, NimvelloTrans;
import 'package:nimvello_flutter_ui/nimvello_flutter_ui.dart'
    show DesignTokens, ResponsiveDataColumn, ResponsiveDataTable;
import 'package:nimvello_offline/nimvello_offline.dart' show OutboxEntry;

import '../expenses_controller.dart';
import '../expenses_model.dart';
import '../expenses_module.dart';

class ExpensesIndexPage extends StatefulWidget {
  final ExpensesController controller;

  const ExpensesIndexPage({required this.controller, super.key});

  @override
  State<ExpensesIndexPage> createState() => _ExpensesIndexPageState();
}

class _ExpensesIndexPageState extends State<ExpensesIndexPage> {
  late final Stream<List<ExpensesModel>> _items;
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
        title: 'common.delete'.trans(),
        message: 'common.confirm_delete'.trans(),
        confirmLabel: 'common.delete'.trans(),
        cancelLabel: 'common.cancel'.trans(),
        destructive: true,
      ),
    );
    if (confirmed) await widget.controller.destroy(id);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tableTheme = theme.extension<DesignTokens>() == null
        ? theme.copyWith(
            extensions: [
              ...theme.extensions.values,
              theme.brightness == Brightness.dark
                  ? DesignTokens.dark
                  : DesignTokens.light,
            ],
          )
        : theme;
    return Scaffold(
      appBar: AppBar(
        title: Text('expenses.title'.trans()),
        actions: <Widget>[
          IconButton(
            tooltip: 'common.refresh'.trans(),
            onPressed: _refresh,
            icon: const Icon(Icons.refresh),
          ),
          IconButton(
            tooltip: 'common.create'.trans(),
            onPressed: () => _open(ExpensesRoutes.create),
            icon: const Icon(Icons.add),
          ),
        ],
      ),
      body: StreamBuilder<Map<String, OutboxEntry>>(
        stream: _refused,
        builder: (context, refusedSnapshot) =>
            StreamBuilder<List<ExpensesModel>>(
              stream: _items,
              builder: (context, snapshot) {
                final refused =
                    refusedSnapshot.data ?? const <String, OutboxEntry>{};
                final rows = snapshot.data ?? const <ExpensesModel>[];
                final table = ResponsiveDataTable<ExpensesModel>(
                  rows: rows,
                  columns: [
                    ResponsiveDataColumn(
                      id: 'name',
                      label: 'expenses.name'.trans(),
                      cell: (item) => Text(
                        item.name.isEmpty
                            ? 'common.untitled'.trans()
                            : item.name,
                      ),
                    ),
                    ResponsiveDataColumn(
                      id: 'amount',
                      label: 'expenses.amount'.trans(),
                      numeric: true,
                      cell: (item) => Text('${item.amount}'),
                    ),
                    ResponsiveDataColumn(
                      id: 'spent_on',
                      label: 'expenses.spent_on'.trans(),
                      cell: (item) => Text(
                        item.spentOn?.toIso8601String().split('T').first ?? '',
                      ),
                    ),
                  ],
                  loading: !snapshot.hasData,
                  empty: Text('common.no_records'.trans()),
                  rowLabel: (item) => item.name,
                  // The edit page of a refused record shows why, instead of a form.
                  onRowTap: (item) => _open(
                    refused.containsKey(item.id)
                        ? ExpensesRoutes.edit(item.id)
                        : ExpensesRoutes.show(item.id),
                  ),
                  rowActions: (item) {
                    if (refused.containsKey(item.id)) {
                      return TextButton.icon(
                        onPressed: () => _open(ExpensesRoutes.edit(item.id)),
                        icon: const Icon(Icons.error_outline),
                        label: Text('common.not_saved'.trans()),
                      );
                    }
                    return Wrap(
                      spacing: 4,
                      children: <Widget>[
                        IconButton(
                          tooltip: 'common.edit'.trans(),
                          onPressed: () => _open(ExpensesRoutes.edit(item.id)),
                          icon: const Icon(Icons.edit),
                        ),
                        IconButton(
                          tooltip: 'common.delete'.trans(),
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
                        for (final MapEntry(key: id, value: entry)
                            in refused.entries)
                          if (!listed.contains(id))
                            ListTile(
                              leading: const Icon(Icons.error_outline),
                              title: Text('common.not_saved'.trans()),
                              subtitle: Text(entry.failure!.message),
                              onTap: () => _open(ExpensesRoutes.edit(id)),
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
