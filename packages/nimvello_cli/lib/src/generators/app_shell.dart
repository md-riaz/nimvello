import '../shared/router_wiring.dart';
import 'users_starter.dart';

String generateAppRoutes(bool withUsers) =>
    '''class AppRoutes {
  static const dashboard = '/dashboard';
${withUsers ? "  static const users = '/users';\n" : ''}}
''';

String generateAppRouter(bool withUsers) =>
    '''import 'package:material_ui/material_ui.dart';
import 'package:nimvello/nimvello.dart';
import 'package:nimvello_flutter_ui/nimvello_flutter_ui.dart' show AdaptiveShell, ShellDestination;

import '../modules/dashboard/dashboard_module.dart';
import '../modules/dashboard/pages/dashboard_page.dart';
${withUsers ? "import '../modules/users/users_module.dart';\n" : ''}// nimvello:crud-imports
import 'app_routes.dart';

class AppRouter {
  const AppRouter._();

  static Route<dynamic> onGenerateRoute(RouteSettings settings) {
    return switch (settings.name) {
      AppRoutes.dashboard => page(
          settings,
          create: DashboardModule.controller,
          builder: (controller) => _shell(
            AppRoutes.dashboard,
            DashboardPage(controller: controller),
          ),
        ),
${withUsers ? usersRoute : ''}      _ => _crudRoute(settings) ?? MaterialPageRoute<void>(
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
      // nimvello:crud-routes
      _ => null,
    };
  }

  $destinationsGetter
    AppRoutes.dashboard: ShellDestination(icon: Icons.dashboard_outlined, label: 'dashboard.title'.trans()),
${withUsers ? usersDestination : ''}    // nimvello:crud-destinations
  };

  static Widget _shell(String route, Widget body) {
    final destinations = _destinations;
    if (destinations.length < 2) return body;
    final routes = destinations.keys.toList();
    final selected = routes.indexOf(route);
    return AdaptiveShell(
      destinations: destinations.values.toList(),
      selectedIndex: selected,
      onDestinationSelected: (index) {
        if (index != selected) Nimvello.nav.offAll<void>(routes[index]);
      },
      body: body,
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
''';

String generateDashboardModule() =>
    '''import 'controllers/dashboard_controller.dart';

class DashboardModule {
  const DashboardModule._();

  static DashboardController controller() => DashboardController();
}
''';

String generateDashboardController() =>
    r'''import 'package:nimvello/nimvello.dart';

class DashboardController extends NimvelloController {
  String get apiBaseUrl => Nimvello.config.apiBaseUrl;
}
''';

const englishTexts = '''{
  "common": {
    "route_not_found": "Route not found"
  },
  "dashboard": {
    "title": "Dashboard",
    "api_base_url": "API base URL",
    "next_step": "Next step",
    "next_step_hint": "Run nimvello make:module posts --crud to add a feature to the app navigation."
  }
}
''';

String generateDashboardPage(String title) =>
    r'''import 'package:material_ui/material_ui.dart';
import 'package:nimvello/nimvello.dart';

import '../controllers/dashboard_controller.dart';

class DashboardPage extends StatelessWidget {
  final DashboardController controller;

  const DashboardPage({required this.controller, super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('dashboard.title'.trans())),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: <Widget>[
          Text('{{title}}', style: Theme.of(context).textTheme.headlineMedium),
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
'''
        .replaceAll('{{title}}', title);

String generateAppTheme() => '''import 'package:material_ui/material_ui.dart';

class AppTheme {
  const AppTheme._();

  static ThemeData light() => ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: Colors.indigo));
  static ThemeData dark() => ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: Colors.indigo, brightness: Brightness.dark));
}
''';

String generatePresetTheme(String preset, String fontArgument) =>
    '''// Flutter UI re-exports material_ui; the direct import is kept on purpose.
// ignore: unnecessary_import
import 'package:material_ui/material_ui.dart';
import 'package:nimvello_flutter_ui/nimvello_flutter_ui.dart';

class AppTheme {
  const AppTheme._();

  static ThemeData light() => ThemePreset.$preset.light($fontArgument);
  static ThemeData dark() => ThemePreset.$preset.dark($fontArgument);
}
''';
