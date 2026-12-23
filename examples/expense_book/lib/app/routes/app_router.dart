import 'package:material_ui/material_ui.dart';
import 'package:nimvello/nimvello.dart';
import 'package:nimvello_flutter_ui/nimvello_flutter_ui.dart'
    show AdaptiveShell, ShellDestination;

import '../modules/dashboard/dashboard_module.dart';
import '../modules/dashboard/pages/dashboard_page.dart';
import '../modules/expenses/expenses_module.dart';
import '../modules/expenses/pages/expenses_index_page.dart';
import '../modules/expenses/pages/expenses_form_page.dart';
import '../modules/expenses/pages/expenses_show_page.dart';
// nimvello:crud-imports
import '../modules/auth/auth_module.dart';
import '../modules/auth/pages/login_page.dart';
import 'app_routes.dart';

class AppRouter {
  const AppRouter._();

  static Route<dynamic> onGenerateRoute(RouteSettings settings) {
    return switch (settings.name) {
      // A guest sees the login page here and continues to this route after
      // signing in. Put routes that guests may open above this case.
      _ when !Nimvello.auth.check => page(
        settings,
        create: AuthModule.loginController,
        builder: (controller) => LoginPage(controller: controller),
      ),
      AppRoutes.login => onGenerateRoute(
        const RouteSettings(name: AppRoutes.dashboard),
      ),
      AppRoutes.dashboard => page(
        settings,
        create: DashboardModule.controller,
        builder: (controller) =>
            _shell(AppRoutes.dashboard, DashboardPage(controller: controller)),
      ),
      _ =>
        _crudRoute(settings) ??
            MaterialPageRoute<void>(
              settings: settings,
              builder: (_) => UnknownRoutePage(routeName: settings.name),
            ),
    };
  }

  static Route<dynamic>? _crudRoute(RouteSettings settings) {
    final uri = Uri.tryParse(settings.name ?? '');
    if (uri == null || uri.hasScheme || uri.hasAuthority) return null;
    final segments = uri.path.split('/');
    final record = segments.length >= 3 ? segments[2] : '';
    final parsedId = int.tryParse(record, radix: 10);
    final id = parsedId?.toString() == record ? parsedId : null;
    return switch ((segments, id)) {
      (['', 'expenses'], _) => page(
        settings,
        create: ExpensesModule.controller,
        builder: (controller) => _shell(
          ExpensesRoutes.index,
          ExpensesIndexPage(controller: controller),
        ),
      ),
      (['', 'expenses', 'create'], _) => page(
        settings,
        create: ExpensesModule.controller,
        builder: (controller) => ExpensesFormPage(controller: controller),
      ),
      (['', 'expenses', final id], _) => page(
        settings,
        create: ExpensesModule.controller,
        builder: (controller) =>
            ExpensesShowPage(controller: controller, id: id),
      ),
      (['', 'expenses', final id, 'edit'], _) => page(
        settings,
        create: ExpensesModule.controller,
        builder: (controller) =>
            ExpensesFormPage(controller: controller, id: id),
      ),
      // nimvello:crud-routes
      _ => null,
    };
  }

  static Map<String, ShellDestination> get _destinations => {
    AppRoutes.dashboard: ShellDestination(
      icon: Icons.dashboard_outlined,
      label: 'dashboard.title'.trans(),
    ),
    ExpensesRoutes.index: ShellDestination(
      icon: Icons.folder_outlined,
      label: 'expenses.title'.trans(),
    ),
    // nimvello:crud-destinations
  };

  static Widget _shell(String route, Widget body) {
    final destinations = _destinations;
    if (destinations.length < 2) return body;
    final routes = destinations.keys.toList();
    final selected = routes.indexOf(route);
    return Builder(
      builder: (context) => AdaptiveShell(
        destinations: destinations.values.toList(),
        selectedIndex: selected,
        onDestinationSelected: (index) {
          if (index == selected) return;
          Navigator.of(context)
              .pushNamedAndRemoveUntil<void>(routes[index], (_) => false);
        },
        body: body,
      ),
    );
  }

  static MaterialPageRoute<void> page<C extends NimvelloController>(
    RouteSettings settings, {
    required C Function() create,
    required Widget Function(C) builder,
  }) {
    return MaterialPageRoute<void>(
      settings: settings,
      builder: (_) => _RouteController(create: create, builder: builder),
    );
  }
}

class _RouteController<C extends NimvelloController> extends StatefulWidget {
  final C Function() create;
  final Widget Function(C) builder;

  const _RouteController({required this.create, required this.builder});

  @override
  State<_RouteController<C>> createState() => _RouteControllerState<C>();
}

class _RouteControllerState<C extends NimvelloController>
    extends State<_RouteController<C>> {
  late final C _controller;

  @override
  void initState() {
    super.initState();
    _controller = widget.create();
    _controller.onStart();
  }

  @override
  void dispose() {
    _controller.onDelete();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(_controller);
}

class UnknownRoutePage extends StatelessWidget {
  final String? routeName;

  const UnknownRoutePage({required this.routeName, super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('common.route_not_found'.trans())),
      body: Center(child: Text(routeName ?? '')),
    );
  }
}
