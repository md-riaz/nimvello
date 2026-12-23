import 'package:material_ui/material_ui.dart';
import 'package:nimvello/nimvello.dart' show NimvelloTrans;

import '../expenses_controller.dart';
import '../expenses_model.dart';

class ExpensesShowPage extends StatefulWidget {
  final ExpensesController controller;
  final String id;

  const ExpensesShowPage({
    required this.controller,
    required this.id,
    super.key,
  });

  @override
  State<ExpensesShowPage> createState() => _ExpensesShowPageState();
}

class _ExpensesShowPageState extends State<ExpensesShowPage> {
  late final Future<ExpensesModel?> _item;

  @override
  void initState() {
    super.initState();
    _item = widget.controller.show(widget.id);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('expenses.details'.trans())),
      body: FutureBuilder<ExpensesModel?>(
        future: _item,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          final item = snapshot.data;
          if (item == null) {
            return Center(
              child: Text(
                widget.controller.errorMessage ??
                    'common.record_not_found'.trans(),
              ),
            );
          }
          return ListView(
            padding: const EdgeInsets.all(16),
            children: <Widget>[
              Text(
                item.name.isEmpty ? 'common.untitled'.trans() : item.name,
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 16),
              ListTile(
                title: Text('expenses.amount'.trans()),
                subtitle: Text('${item.amount}'),
              ),
              ListTile(
                title: Text('expenses.spent_on'.trans()),
                subtitle: Text(
                  item.spentOn?.toIso8601String().split('T').first ?? '',
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
