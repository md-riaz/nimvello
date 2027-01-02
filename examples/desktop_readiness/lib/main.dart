import 'dart:io';

import 'package:nimvello_flutter_ui/nimvello_flutter_ui.dart';
import 'package:nimvello/nimvello.dart';
import 'package:nimvello_notifications/nimvello_notifications.dart';
import 'package:nimvello_app_updates/nimvello_app_updates.dart';
import 'package:nimvello_db/nimvello_db.dart';
import 'package:nimvello_desktop/nimvello_desktop.dart';
import 'package:nimvello_local_notifications/nimvello_local_notifications.dart';
import 'package:nimvello_offline/nimvello_offline.dart';
import 'package:nimvello_realtime/nimvello_realtime.dart';

import 'src/contracts/realtime_port.dart';
import 'src/controllers/readiness_controller.dart';
import 'src/data/readiness_database.dart';
import 'src/diagnostics/diagnostics_log.dart';
import 'src/diagnostics/window_event_log.dart';
import 'src/models/work_item.dart';
import 'src/services/readiness_coordinator.dart';
import 'src/services/realtime_readiness_scenario.dart';
import 'src/ui/readiness_app.dart';

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();

  const startup = DesktopStartup();
  try {
    await startup.setStage(StartupStage.loadingData);
    await _start(args);
  } on Object {
    // Offers to try again or exit, because there is no page to show it on.
    await startup.reportFailure();
    rethrow;
  }
}

/// `--startup-delay=<seconds>` and `--startup-failure` simulate a slow and a
/// failed start, to see what the native startup window does.
/// `--window-events=<file>` logs window events.
Future<void> _simulateStartup(List<String> args) async {
  const events = '--window-events=';
  const delay = '--startup-delay=';
  for (final argument in args) {
    if (argument.startsWith(events)) {
      logWindowEvents(argument.substring(events.length));
    } else if (argument.startsWith(delay)) {
      final seconds = int.tryParse(argument.substring(delay.length)) ?? 0;
      await Future<void>.delayed(Duration(seconds: seconds));
    }
  }
  if (args.contains('--startup-failure')) {
    throw StateError('Simulated startup failure.');
  }
}

/// `--exit-smoke=<file>` is for `tool/windows_startup_smoke.py`: it writes to
/// the file how the previous session ended, the desktop events, and the answer
/// of one Store update check and download. With
/// `--quit` it then quits through [NimvelloDesktop].
Future<void> _exitSmoke(List<String> args) async {
  const prefix = '--exit-smoke=';
  final argument = args.where((a) => a.startsWith(prefix)).firstOrNull;
  if (argument == null) return;

  final file = File(argument.substring(prefix.length));
  void record(String line) =>
      file.writeAsStringSync('$line\n', mode: FileMode.append, flush: true);

  final previous = NimvelloDesktop.previousSession;
  record('previous=${previous.outcome.name},${previous.exitIntent?.name}');
  NimvelloDesktop.events.listen((event) => record(event.type.name));
  final updates = NimvelloAppUpdates.updates;
  Future<String> answer(Future<Enum> Function() call) async {
    try {
      return (await call()).name;
    } on AppUpdateException {
      return 'failed';
    }
  }

  final check = await answer(() async => (await updates.check()).status);
  // An offer the Store never made, so that the call reaches the native code.
  final download = await answer(
    () => updates.download((
      status: UpdateStatus.available,
      version: null,
      canUpdateInApp: true,
    )),
  );
  record('download=$download');
  record('check=$check');
  if (!args.contains('--quit')) return;
  await WidgetsBinding.instance.waitUntilFirstFrameRasterized;
  await Future<void>.delayed(const Duration(seconds: 2));
  await NimvelloDesktop.quit();
}

Future<void> _start(List<String> args) async {
  final desktopConfig = DesktopConfig(
    // The same ID as in windows/runner/main.cpp.
    appId: 'dev.nimvello.desktop_readiness',
    appName: 'Nimvello Desktop Readiness',
    launchArguments: args,
    tray: const TrayConfig(
      iconAsset: 'windows/runner/resources/app_icon.ico',
      tooltip: 'Nimvello Desktop Readiness',
    ),
    closeToTray: true,
    sessionLedger: true,
    minimumSize: const Size(640, 480),
    initialSize: const Size(1100, 760),
  );

  await Nimvello.boot(
    config: const NimvelloConfig(
      appName: 'Nimvello Desktop Readiness',
      apiBaseUrl: 'http://localhost',
    ),
    plugins: [
      NimvelloDbPlugin.fromSchema(readinessDbSchema),
      NimvelloDesktopPlugin(config: desktopConfig),
      NimvelloAppUpdatesPlugin(),
      const NimvelloRealtimePlugin(),
    ],
  );
  await _simulateStartup(args);

  final diagnostics = ReadinessDiagnosticsLog();
  final connectivity = ToggleConnectivitySource(online: true);
  final realtime = SimulatedRealtimeAdapter();
  final gateway = SimulatedRemoteGateway();
  final packageConnection = SimulatedPackageConnection();
  final realtimeScenario = RealtimeReadinessScenario(
    connection: packageConnection,
    diagnostics: diagnostics,
    subscribe: (topic, parameters) async {
      diagnostics.record('realtime-client', 'Subscription restored');
    },
    unsubscribe: (topic) async {},
  );
  final database = Get.find<AppDatabase>();
  final desktop = Get.find<DesktopService>();

  // The app has no users and no server, so it uses the local notification
  // contract itself instead of the notifications plugin.
  final notifications =
      Platform.isWindows || Platform.isMacOS || Platform.isLinux
      ? LocalNotificationsAdapter()
      : null;

  final store = ReadinessWorkStore(
    database: database,
    connectivity: connectivity,
    gateway: gateway,
    diagnostics: diagnostics,
  );

  final coordinator = ReadinessCoordinator(
    desktop: desktop,
    notifications: notifications ?? const NoopLocalNotificationAdapter(),
    realtime: realtime,
    gateway: gateway,
    store: store,
    connectivity: connectivity,
    diagnostics: diagnostics,
    realtimeScenario: realtimeScenario,
  );
  await coordinator.initialize();
  try {
    await notifications?.init();
    await notifications?.requestPermission();
  } on Object {
    // Headless or unsupported environments continue with notifications inactive.
  }

  final controller = Get.put(
    ReadinessController(
      coordinator: coordinator,
      store: store,
      diagnosticsLog: diagnostics,
    ),
  );

  var remoteCounter = 1;
  runApp(
    ReadinessApp(
      controller: controller,
      onHideToTray: coordinator.hideToTray,
      onRestoreFromTray: coordinator.restoreFromTray,
      onTriggerConflict: () {
        gateway.conflictOnNextSync = true;
        diagnostics.record('simulation', 'Armed conflict on next sync');
      },
      onEmitRemoteEvent: () {
        final seq = remoteCounter++;
        final message = RealtimeMessage(
          id: 'evt-sim-$seq',
          topic: 'work-items',
          cursor: 'cur-sim-$seq',
          data: const {},
        );
        realtimeScenario.history.add(message);
        packageConnection.emit(message);
        realtime.emitRemoteEvent(
          ReadinessRealtimeEvent(
            id: 'evt-sim-$seq',
            cursor: 'cur-sim-$seq',
            item: WorkItem(
              id: 'WI-103',
              title: 'Remote update #$seq',
              priority: 2,
              version: seq + 1,
              syncStatus: SyncStatus.synced,
              updatedAt: DateTime.now().toUtc(),
            ),
          ),
        );
      },
      onSimulateNotification: (itemId) async {
        desktop.reportNotificationActivation(
          id: 'notif-$itemId-${DateTime.now().millisecondsSinceEpoch}',
          data: {'itemId': itemId},
        );
      },
      onSimulateMalformedNotification: () {
        desktop.reportNotificationActivation(
          id: 'notif-malformed-${DateTime.now().millisecondsSinceEpoch}',
          data: const {'unexpected': 123},
        );
      },
    ),
  );
  await _exitSmoke(args);
}
