const usersRoute = '''      AppRoutes.users => page(
          settings,
          create: UsersModule.controller,
          builder: (controller) => _shell(
            AppRoutes.users,
            UsersPage(controller: controller),
          ),
        ),
''';

const usersDestination =
    "    AppRoutes.users: const ShellDestination(icon: Icons.people_outline, label: 'Users'),\n";

const usersStarter = '''import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:nimvello/nimvello.dart';

class User {
  const User(this.name);

  final String name;
}

class UsersModule {
  static UsersController controller() => UsersController(loadSampleUsers);
}

Future<List<User>> loadSampleUsers() async => const [
  User('Ada Lovelace'),
  User('Grace Hopper'),
];

class UsersController extends NimvelloController {
  UsersController(this.loadUsers);

  final Future<List<User>> Function() loadUsers;
  final users = <User>[].obs;

  @override
  void onInit() {
    super.onInit();
    unawaited(reload());
  }

  Future<void> reload() async {
    final result = await run(loadUsers, reportError: false);
    if (result case Success(:final value) when !isClosed) users.assignAll(value);
  }
}

class UsersPage extends StatelessWidget {
  const UsersPage({required this.controller, super.key});

  final UsersController controller;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Users')),
    body: Obx(() {
      if (controller.loading.value) {
        return const Center(child: CircularProgressIndicator());
      }
      if (controller.failure != null) {
        return Center(
          child: TextButton(
            onPressed: controller.reload,
            child: const Text('Could not load users. Retry'),
          ),
        );
      }
      final users = controller.users;
      if (users.isEmpty) return const Center(child: Text('No users yet'));
      return ListView.builder(
        itemCount: users.length,
        itemBuilder: (context, index) => ListTile(
          title: Text(users[index].name),
        ),
      );
    }),
  );
}
''';
