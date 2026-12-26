import 'package:material_ui/material_ui.dart';
import 'package:nimvello/nimvello.dart'
    show ConfirmationRequest, Nimvello, NimvelloTrans;
import 'package:nimvello_flutter_ui/nimvello_flutter_ui.dart'
    show DesignTokens, ResponsiveDataColumn, ResponsiveDataTable;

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

  @override
  void initState() {
    super.initState();
    _items = widget.controller.watch();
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
      body: StreamBuilder<List<ExpensesModel>>(
        stream: _items,
        builder: (context, snapshot) {
          final table = ResponsiveDataTable<ExpensesModel>(
            rows: snapshot.data ?? const [],
            columns: [
              ResponsiveDataColumn(
                id: 'name',
                label: 'expenses.name'.trans(),
                cell: (item) => Text(
                  item.name.isEmpty ? 'common.untitled'.trans() : item.name,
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
            onRowTap: (item) => _open(ExpensesRoutes.show(item.id)),
            rowActions: (item) => Wrap(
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
            ),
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
