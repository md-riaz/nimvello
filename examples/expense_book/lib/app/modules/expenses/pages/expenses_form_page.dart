import 'package:material_ui/material_ui.dart';
import 'package:nimvello/nimvello.dart'
    show
        ConfirmationRequest,
        Failed,
        Nimvello,
        NimvelloFailureMessage,
        NimvelloTrans,
        Obx,
        Result,
        Success;
import 'package:nimvello_flutter_ui/nimvello_flutter_ui.dart'
    show DateFormField;
import 'package:nimvello_offline/nimvello_offline.dart' show OutboxEntry;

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
  Future<Result<ExpensesModel>>? _item;
  late final Stream<Map<String, OutboxEntry>> _refused;

  @override
  void initState() {
    super.initState();
    _refused = widget.controller.watchRefused();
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
    if (saved is Failed || !mounted) return;
    final route = ModalRoute.of(context);
    if (route == null || !route.isCurrent) return;
    if (route.canPop) {
      Nimvello.nav.back<void>();
    } else {
      Nimvello.nav.off<void>(ExpensesRoutes.index);
    }
  }

  void _leave() {
    final route = ModalRoute.of(context);
    if (route == null || !route.isCurrent) return;
    if (route.canPop) {
      Nimvello.nav.back<void>();
    } else {
      Nimvello.nav.off<void>(ExpensesRoutes.index);
    }
  }

  Future<void> _retry(OutboxEntry entry) async {
    await widget.controller.retry(entry);
    if (mounted) _leave();
  }

  Future<void> _discard(String id) async {
    final confirmed = await Nimvello.feedback.confirm(
      ConfirmationRequest(
        title: 'common.discard'.trans(),
        message: 'common.confirm_discard'.trans(),
        confirmLabel: 'common.discard'.trans(),
        cancelLabel: 'common.cancel'.trans(),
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
        Text(
          'common.not_saved'.trans(),
          style: Theme.of(context).textTheme.titleLarge,
        ),
        Text(failure.message),
        for (final MapEntry(key: field, value: messages)
            in failure.errors.entries)
          Text('$field: ${messages.join(' ')}'),
        const SizedBox(height: 16),
        OverflowBar(
          spacing: 8,
          children: <Widget>[
            TextButton(
              onPressed: () => _discard(id),
              child: Text('common.discard'.trans()),
            ),
            FilledButton(
              onPressed: () => _retry(entry),
              child: Text('common.retry'.trans()),
            ),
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
      body: _unlessRefused(
        FutureBuilder<Result<ExpensesModel>>(
          future: _item,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator());
            }
            final ExpensesModel? item;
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
      ),
    );
  }
}
