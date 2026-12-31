import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import 'local_notifications_client.dart';

/// The default, real [LocalNotificationsClient] implementation, backed by
/// `flutter_local_notifications`.
///
/// This is where every `flutter_local_notifications`-specific type lives
/// (Android/Darwin initialization settings, notification channel/details,
/// `TZDateTime` conversion) so that the adapter's id mapping logic stays
/// plugin-agnostic and unit-testable.
///
/// [initialize] does not prompt. Ask for the OS notification permission
/// (Android 13+, iOS, macOS) with [requestPermission].
class FlutterLocalNotificationsClient
    implements
        LocalNotificationsStartupClient,
        LocalNotificationsPermissionClient {
  FlutterLocalNotificationsClient({
    FlutterLocalNotificationsPlugin? plugin,
    this._androidDefaultIcon = '@mipmap/ic_launcher',
    this._channelId = 'velora_default_channel',
    this._channelName = 'Nimvello Notifications',
    this._channelDescription = 'Default notification channel for this app.',
    this._androidScheduleMode = AndroidScheduleMode.inexactAllowWhileIdle,
    this.windowsAppName,
    this.windowsAppUserModelId,
    this.windowsGuid,
    this.windowsIconPath,
  }) : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  final FlutterLocalNotificationsPlugin _plugin;
  final String _androidDefaultIcon;
  final String _channelId;
  final String _channelName;
  final String _channelDescription;
  final AndroidScheduleMode _androidScheduleMode;

  /// Windows-specific initialization settings. All optional — when null, the
  /// platform default applies.
  final String? windowsAppName;
  final String? windowsAppUserModelId;
  final String? windowsGuid;
  final String? windowsIconPath;

  bool _timeZonesInitialized = false;

  @override
  Future<void> initialize({
    void Function({
      required int id,
      String? actionId,
      String? input,
      String? payload,
      Map<String, dynamic> data,
    })?
    onActivation,
  }) => _initialize(onActivation: onActivation);

  @override
  Future<void> initializeWithStartup({
    required void Function({
      required int id,
      String? actionId,
      String? input,
      String? payload,
      Map<String, dynamic> data,
    })
    onActivation,
    required void Function({
      required int id,
      String? actionId,
      String? input,
      String? payload,
      Map<String, dynamic> data,
    })
    onStartupActivation,
  }) => _initialize(
    onActivation: onActivation,
    onStartupActivation: onStartupActivation,
  );

  Future<void> _initialize({
    void Function({
      required int id,
      String? actionId,
      String? input,
      String? payload,
      Map<String, dynamic> data,
    })?
    onActivation,
    void Function({
      required int id,
      String? actionId,
      String? input,
      String? payload,
      Map<String, dynamic> data,
    })?
    onStartupActivation,
  }) async {
    if (!_timeZonesInitialized) {
      tz_data.initializeTimeZones();
      try {
        final info = await FlutterTimezone.getLocalTimezone();
        tz.setLocalLocation(tz.getLocation(info.identifier));
      } catch (_) {
        tz.setLocalLocation(tz.getLocation('UTC'));
      }
      _timeZonesInitialized = true;
    }

    final androidSettings = AndroidInitializationSettings(_androidDefaultIcon);
    // The plugin's default is to prompt right here.
    const darwinSettings = DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
    );

    WindowsInitializationSettings? windowsSettings;
    if (!kIsWeb && Platform.isWindows) {
      windowsSettings = WindowsInitializationSettings(
        appName: windowsAppName ?? 'Nimvello',
        appUserModelId: windowsAppUserModelId ?? '',
        guid: windowsGuid ?? '',
        iconPath: windowsIconPath,
      );
    }

    final initializationSettings = InitializationSettings(
      android: androidSettings,
      iOS: darwinSettings,
      macOS: darwinSettings,
      linux: const LinuxInitializationSettings(defaultActionName: 'Open'),
      windows: windowsSettings,
    );

    void Function(NotificationResponse)? responseCallback;
    if (onActivation != null) {
      responseCallback = (response) => _report(response, onActivation);
    }

    await _plugin.initialize(
      settings: initializationSettings,
      onDidReceiveNotificationResponse: responseCallback,
    );
    if (onStartupActivation != null) {
      final launchDetails = await _plugin.getNotificationAppLaunchDetails();
      final response = launchDetails?.notificationResponse;
      if (launchDetails?.didNotificationLaunchApp == true && response != null) {
        _report(response, onStartupActivation);
      }
    }
  }

  static const _actionKey = 'nimvello_action';
  static const _payloadKey = 'nimvello_payload';

  /// Windows reports the arguments of what was pressed as both the action id
  /// and the payload: for a tap the payload itself, for a button what
  /// [_notificationDetails] put there.
  void _report(
    NotificationResponse response,
    void Function({
      required int id,
      String? actionId,
      String? input,
      String? payload,
      Map<String, dynamic> data,
    })
    report,
  ) {
    var actionId = response.actionId;
    var payload = response.payload;
    if (actionId != null && actionId == payload) {
      Map<Object?, Object?>? arguments;
      try {
        arguments = jsonDecode(actionId) as Map<Object?, Object?>;
      } on Object {
        // A button shown by an earlier version: only its action id.
      }
      if (arguments?[_actionKey] case final String pressed) {
        actionId = pressed;
        payload = arguments?[_payloadKey] as String?;
      } else if (arguments != null || actionId.isEmpty) {
        actionId = null;
      } else {
        payload = null;
      }
    }
    report(
      id: response.id ?? 0,
      actionId: actionId,
      input: response.input,
      payload: payload,
      data: response.data,
    );
  }

  @override
  Future<bool> requestPermission() async {
    var refused = false;
    try {
      refused |=
          await _plugin
              .resolvePlatformSpecificImplementation<
                AndroidFlutterLocalNotificationsPlugin
              >()
              ?.requestNotificationsPermission() ==
          false;
    } catch (_) {}

    try {
      refused |=
          await _plugin
              .resolvePlatformSpecificImplementation<
                IOSFlutterLocalNotificationsPlugin
              >()
              ?.requestPermissions(alert: true, badge: true, sound: true) ==
          false;
    } catch (_) {}

    try {
      refused |=
          await _plugin
              .resolvePlatformSpecificImplementation<
                MacOSFlutterLocalNotificationsPlugin
              >()
              ?.requestPermissions(alert: true, badge: true, sound: true) ==
          false;
    } catch (_) {}
    return !refused;
  }

  @override
  Future<void> show(
    int id,
    String? title,
    String? body, {
    String? payload,
    List<Map<String, String?>> actions = const [],
    bool silent = false,
  }) {
    return _plugin.show(
      id: id,
      title: title,
      body: body,
      notificationDetails: _notificationDetails(
        actions: actions,
        silent: silent,
        payload: payload,
      ),
      payload: payload,
    );
  }

  @override
  Future<void> zonedSchedule(
    int id,
    String? title,
    String? body,
    DateTime dateTime, {
    String? payload,
  }) {
    final scheduledDate = tz.TZDateTime.from(dateTime, tz.local);
    return _plugin.zonedSchedule(
      id: id,
      title: title,
      body: body,
      scheduledDate: scheduledDate,
      notificationDetails: _notificationDetails(),
      androidScheduleMode: _androidScheduleMode,
      payload: payload,
    );
  }

  @override
  Future<void> cancel(int id) => _plugin.cancel(id: id);

  @override
  Future<void> cancelAll() => _plugin.cancelAll();

  NotificationDetails _notificationDetails({
    List<Map<String, String?>> actions = const [],
    bool silent = false,
    String? payload,
  }) {
    final windowsActions = <WindowsAction>[];
    final windowsInputs = <WindowsInput>[];
    for (final action in actions) {
      final id = action['id'];
      final label = action['label'];
      if (id == null || label == null) continue;

      final arguments = jsonEncode({_actionKey: id, _payloadKey: payload});
      final placeholder = action['textInputPlaceholder'];
      if (placeholder != null) {
        windowsInputs.add(
          WindowsTextInput(id: id, placeHolderContent: placeholder),
        );
        windowsActions.add(
          WindowsAction(content: label, arguments: arguments, inputId: id),
        );
      } else {
        windowsActions.add(WindowsAction(content: label, arguments: arguments));
      }
    }

    return NotificationDetails(
      android: AndroidNotificationDetails(
        _channelId,
        _channelName,
        channelDescription: _channelDescription,
        playSound: !silent,
        enableVibration: !silent,
      ),
      iOS: DarwinNotificationDetails(presentSound: !silent),
      macOS: DarwinNotificationDetails(presentSound: !silent),
      windows: (windowsActions.isNotEmpty || windowsInputs.isNotEmpty)
          ? WindowsNotificationDetails(
              actions: windowsActions,
              inputs: windowsInputs,
            )
          : null,
    );
  }
}
