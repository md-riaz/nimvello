import 'package:material_ui/material_ui.dart';
import 'package:nimvello/nimvello.dart';

import '../controllers/dashboard_controller.dart';
import '../../auth/widgets/logout_button.dart';

class DashboardPage extends StatelessWidget {
  final DashboardController controller;

  const DashboardPage({required this.controller, super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('dashboard.title'.trans()),
        actions: const [LogoutButton()],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: <Widget>[
          Text(
            'Expense Book',
            style: Theme.of(context).textTheme.headlineMedium,
          ),
          const SizedBox(height: 16),
          Card(
            child: ListTile(
              leading: const Icon(Icons.cloud),
              title: Text('dashboard.api_base_url'.trans()),
              subtitle: Text(controller.apiBaseUrl),
            ),
          ),
          Card(
            child: ListTile(
              leading: const Icon(Icons.extension),
              title: Text('dashboard.next_step'.trans()),
              subtitle: Text('dashboard.next_step_hint'.trans()),
            ),
          ),
        ],
      ),
    );
  }
}
