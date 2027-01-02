import 'templates.g.dart';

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

final usersStarter = appUsersStarterDart.render();
