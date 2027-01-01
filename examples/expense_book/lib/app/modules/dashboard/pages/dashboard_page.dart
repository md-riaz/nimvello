import 'package:material_ui/material_ui.dart';
import 'package:nimvello/nimvello.dart';

import '../../auth/widgets/logout_button.dart';
import '../controllers/dashboard_controller.dart';

class DashboardPage extends StatelessWidget {
  final DashboardController controller;

  const DashboardPage({required this.controller, super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('dashboard.title'.trans()),
        actions: [
          TextButton(
            onPressed: controller.switchLanguage,
            child: Text('dashboard.language'.trans()),
          ),
          const LogoutButton(),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: <Widget>[
          Card(
            child: Obx(
              () => ListTile(
                title: Text('dashboard.total'.trans()),
                subtitle: Text(
                  '${controller.total.value}',
                  style: Theme.of(context).textTheme.headlineMedium,
                ),
              ),
            ),
          ),
          Card(
            child: Obx(() {
              final waiting = controller.waiting.value;
              return ListTile(
                leading: Icon(
                  waiting == 0 ? Icons.cloud_done : Icons.cloud_off,
                ),
                title: Text(
                  waiting == 0
                      ? 'dashboard.synced'.trans()
                      : 'dashboard.waiting'.trans({'count': waiting}),
                ),
              );
            }),
          ),
        ],
      ),
    );
  }
}
