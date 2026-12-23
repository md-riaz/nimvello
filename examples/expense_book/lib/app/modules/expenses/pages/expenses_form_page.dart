import 'package:material_ui/material_ui.dart';
import 'package:nimvello/nimvello.dart' show NimvelloTrans, Obx;
import 'package:nimvello_flutter_ui/nimvello_flutter_ui.dart'
    show DateFormField;

import '../expenses_controller.dart';
import '../expenses_model.dart';
import '../expenses_module.dart';

/// Creates a record, or edits the one with [id].
class ExpensesFormPage extends StatefulWidget {
  final ExpensesController controller;
  final String? id;

  const ExpensesFormPage({required this.controller, this.id, super.key});

  @override
  State<ExpensesFormPage> createState() => _ExpensesFormPageState();
}

class _ExpensesFormPageState extends State<ExpensesFormPage> {
  final _data = <String, dynamic>{};
  Future<ExpensesModel?>? _item;

  @override
  void initState() {
    super.initState();
    final id = widget.id;
    if (id != null) _item = widget.controller.show(id);
  }

  Future<void> _save(ExpensesModel? item) async {
    final controller = widget.controller;
    if (controller.loading.value) return;
    if (!controller.validateForm()) return;
    controller.formKey.currentState!.save();
    final id = widget.id;
    final data = <String, dynamic>{...?item?.toJson(), ..._data};
    final saved = id == null
        ? await controller.create(data)
        : await controller.updateRecord(id, data);
    if (saved == null || !mounted) return;
    if (ModalRoute.of(context)?.isCurrent != true) return;
    final navigator = Navigator.of(context);
    if (navigator.canPop()) {
      navigator.pop();
    } else {
      navigator.pushReplacementNamed<void, void>(ExpensesRoutes.index);
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final editing = widget.id != null;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          editing ? 'expenses.edit'.trans() : 'expenses.create'.trans(),
        ),
      ),
      body: FutureBuilder<ExpensesModel?>(
        future: _item,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          final item = snapshot.data;
          if (editing && item == null) {
            return Center(
              child: Text(
                controller.errorMessage ?? 'common.record_not_found'.trans(),
              ),
            );
          }
          return Form(
            key: controller.formKey,
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: <Widget>[
                TextFormField(
                  initialValue: item?.name,
                  decoration: InputDecoration(
                    labelText: 'expenses.name'.trans(),
                  ),
                  validator: controller.rules('name', 'required|max:255'),
                  onSaved: (value) => _data['name'] = value?.trim(),
                ),
                const SizedBox(height: 16),
                TextFormField(
                  initialValue: item?.amount.toString(),
                  decoration: InputDecoration(
                    labelText: 'expenses.amount'.trans(),
                  ),
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  validator: controller.rules(
                    'amount',
                    'required|numeric|min:0',
                  ),
                  onSaved: (value) =>
                      _data['amount'] = num.parse(value!.trim()),
                ),
                const SizedBox(height: 16),
                DateFormField(
                  initialValue: item?.spentOn ?? DateTime.now(),
                  decoration: InputDecoration(
                    labelText: 'expenses.spent_on'.trans(),
                  ),
                  firstDate: DateTime(2000),
                  lastDate: DateTime(2100),
                  validator: controller.rules('spent_on', 'required|date'),
                  onSaved: (value) => _data['spent_on'] = value!
                      .toIso8601String()
                      .split('T')
                      .first,
                ),
                const SizedBox(height: 16),
                Obx(
                  () => FilledButton(
                    onPressed: controller.loading.value
                        ? null
                        : () => _save(item),
                    child: Text('common.save'.trans()),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
