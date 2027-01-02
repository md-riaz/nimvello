import 'dart:async';

import '../event.dart';
import '../hotkey/hotkey.dart';
import '../ports.dart';
import 'async.dart';
import 'contracts.dart';
import 'startup_report.dart';

/// Owns the global hotkeys: which are wanted, registered, held down and in
/// conflict. Changes run one at a time, in the order they were asked for.
final class HotkeyController {
  HotkeyController({
    required this._port,
    required this._events,
    required this._disposal,
    required this._session,
    required this._startup,
    required this._capabilities,
  });

  final HotkeyPort? _port;
  final DesktopEventSink _events;
  final DisposalState _disposal;
  final SessionConditions _session;
  final StartupReadiness _startup;
  final CapabilityReporter _capabilities;

  final SerialQueue _updates = SerialQueue();
  final Map<String, HotkeyDefinition> _desired = {};
  final Map<String, HotkeyDefinition> _registered = {};
  final Map<String, String> _conflicts = {};
  final Set<String> _held = {};
  StreamSubscription<HotkeySignal>? _signals;
  bool _available = false;

  bool get isAvailable => _available;

  Map<String, HotkeyDefinition> get registered => Map.unmodifiable(_registered);

  Map<String, String> get conflicts => Map.unmodifiable(_conflicts);

  /// Completes when the changes asked for so far are done.
  Future<void> get idle => _updates.idle;

  /// Starts listening and registers the [configured] hotkeys.
  Future<void> start(
    StartupReport report,
    List<HotkeyDefinition> configured,
  ) async {
    final port = _port;
    StreamSubscription<HotkeySignal>? subscription;
    _available =
        port != null &&
        await report.attempt('hotkeys', () async {
          if (!await port.start()) return false;
          subscription = port.signals.listen(
            _onSignal,
            onError: (_) {
              /* degraded; stream stays open */
            },
          );
          return true;
        });
    if (_available) {
      _signals = subscription;
    } else {
      await subscription?.cancel();
    }

    if (_available && configured.isNotEmpty) {
      for (final hotkey in configured) {
        if (hotkey.id.trim().isEmpty) continue;
        _desired[hotkey.id] = hotkey;
      }
      for (final hotkey in List<HotkeyDefinition>.of(_desired.values)) {
        await _registerSingle(hotkey);
      }
    }
  }

  Future<HotkeyRegistrationResult> register(HotkeyDefinition hotkey) =>
      _updates.add(() => _performRegister(hotkey));

  Future<void> unregister(String id) =>
      _updates.add(() => _performUnregister(id));

  Future<Map<String, HotkeyRegistrationResult>> setAll(
    List<HotkeyDefinition> hotkeys,
  ) => _updates.add(() => _performSetAll(hotkeys));

  Future<void> unregisterAll() => _updates.add(_performUnregisterAll);

  /// Gives every hotkey up for good, before the app quits.
  Future<void> releaseForQuit() => _updates.add(() async {
    if (_disposal.isDisposed) return;
    await _forgetAll(reason: 'quit');
  });

  /// Unregisters while asleep, keeping what is wanted for [resume].
  Future<void> suspend() => _updates.add(() async {
    final port = _port;
    if (_disposal.isDisposed || !_available || port == null) return;
    _releaseAllHeld(reason: 'suspending');
    _registered.clear();
    await ignoreErrors(() => port.unregisterAll());
    _publish();
  });

  Future<void> resume() => _updates.add(() async {
    if (_disposal.isDisposed || _session.isExiting || _session.isAsleep) {
      return;
    }
    if (!_available || _port == null) return;
    for (final hotkey in List<HotkeyDefinition>.of(_desired.values)) {
      await _registerSingle(hotkey);
    }
    _publish();
  });

  Future<void> cancelSubscriptions() async => _signals?.cancel();

  void _publish() =>
      _capabilities.setHotkeys(available: _available, conflicts: _conflicts);

  Future<void> dispose() async {
    _desired.clear();
    _registered.clear();
    _conflicts.clear();
    _held.clear();
    await ignoreErrors(() async => _port?.stop());
    _available = false;
  }

  Future<HotkeyRegistrationResult> _performRegister(
    HotkeyDefinition hotkey,
  ) async {
    await _startup.ready();
    if (_disposal.isDisposed) {
      return _failed(hotkey, 'Desktop coordinator has been disposed.');
    }
    if (hotkey.id.trim().isEmpty) {
      return _failed(hotkey, 'Hotkey id must not be empty.');
    }
    if (!_available || _port == null) return _unsupported(hotkey);
    _desired[hotkey.id] = hotkey;
    if (_session.isAsleep) {
      _releaseHeld(hotkey.id, reason: 'replaced');
      _registered.remove(hotkey.id);
      _conflicts.remove(hotkey.id);
      _publish();
      return _accepted(hotkey);
    }
    final result = await _registerSingle(hotkey);
    _publish();
    return result;
  }

  Future<void> _performUnregister(String id) async {
    await _startup.ready();
    if (_disposal.isDisposed) return;
    _desired.remove(id);
    _conflicts.remove(id);
    _releaseHeld(id, reason: 'unregistered');
    final port = _port;
    if (_registered.remove(id) != null && _available && port != null) {
      await ignoreErrors(() => port.unregister(id));
    }
    _publish();
  }

  Future<Map<String, HotkeyRegistrationResult>> _performSetAll(
    List<HotkeyDefinition> hotkeys,
  ) async {
    await _startup.ready();
    final results = <String, HotkeyRegistrationResult>{};
    if (_disposal.isDisposed) {
      for (final hotkey in hotkeys) {
        results[hotkey.id] = _failed(
          hotkey,
          'Desktop coordinator has been disposed.',
        );
      }
      return Map.unmodifiable(results);
    }
    final port = _port;
    if (!_available || port == null) {
      for (final hotkey in hotkeys) {
        results[hotkey.id] = _unsupported(hotkey);
      }
      return Map.unmodifiable(results);
    }

    final nextById = <String, HotkeyDefinition>{};
    for (final hotkey in hotkeys) {
      if (hotkey.id.trim().isEmpty) {
        results[hotkey.id] = _failed(hotkey, 'Hotkey id must not be empty.');
        continue;
      }
      nextById[hotkey.id] = hotkey;
    }

    final existingIds = List<String>.of(_desired.keys);
    for (final id in existingIds) {
      final next = nextById[id];
      if (next == null || _registered[id] != next) {
        _desired.remove(id);
        _conflicts.remove(id);
        _releaseHeld(id, reason: next == null ? 'unregistered' : 'replaced');
        if (_registered.remove(id) != null && !_session.isAsleep) {
          await ignoreErrors(() => port.unregister(id));
        }
      }
    }

    for (final hotkey in nextById.values) {
      _desired[hotkey.id] = hotkey;
      if (_session.isAsleep || _registered[hotkey.id] == hotkey) {
        results[hotkey.id] = _accepted(hotkey);
        continue;
      }
      results[hotkey.id] = await _registerSingle(hotkey);
    }

    _publish();
    return Map.unmodifiable(results);
  }

  Future<void> _performUnregisterAll() async {
    await _startup.ready();
    if (_disposal.isDisposed) return;
    await _forgetAll(reason: 'unregistered');
  }

  Future<void> _forgetAll({required String reason}) async {
    _desired.clear();
    _conflicts.clear();
    _releaseAllHeld(reason: reason);
    _registered.clear();
    final port = _port;
    if (_available && port != null) {
      await ignoreErrors(() => port.unregisterAll());
    }
    _publish();
  }

  Future<HotkeyRegistrationResult> _registerSingle(
    HotkeyDefinition hotkey,
  ) async {
    final port = _port;
    if (port == null || !_available) return _unsupported(hotkey);
    if (_registered.containsKey(hotkey.id)) {
      _releaseHeld(hotkey.id, reason: 'replaced');
      await ignoreErrors(() => port.unregister(hotkey.id));
      _registered.remove(hotkey.id);
    }
    final HotkeyRegistrationResult result;
    try {
      result = await port.register(hotkey);
    } on Object catch (error) {
      _registered.remove(hotkey.id);
      _conflicts.remove(hotkey.id);
      return _failed(hotkey, '$error');
    }
    if (result.isRegistered) {
      _registered[hotkey.id] = hotkey;
      _conflicts.remove(hotkey.id);
    } else {
      _registered.remove(hotkey.id);
      if (result.isConflict) {
        _conflicts[hotkey.id] =
            result.error ??
            'Shortcut ${hotkey.shortcut.toAcceleratorString()} is already registered.';
      } else {
        _conflicts.remove(hotkey.id);
      }
    }
    return result;
  }

  HotkeyRegistrationResult _accepted(HotkeyDefinition hotkey) =>
      HotkeyRegistrationResult(
        id: hotkey.id,
        shortcut: hotkey.shortcut,
        status: HotkeyRegistrationStatus.registered,
      );

  HotkeyRegistrationResult _failed(HotkeyDefinition hotkey, String error) =>
      HotkeyRegistrationResult(
        id: hotkey.id,
        shortcut: hotkey.shortcut,
        status: HotkeyRegistrationStatus.failed,
        error: error,
      );

  HotkeyRegistrationResult _unsupported(HotkeyDefinition hotkey) =>
      HotkeyRegistrationResult(
        id: hotkey.id,
        shortcut: hotkey.shortcut,
        status: HotkeyRegistrationStatus.unsupported,
        error: 'Global hotkeys are not available on this platform.',
      );

  void _onSignal(HotkeySignal signal) {
    if (_disposal.isDisposed || _session.isAsleep) return;
    final definition = _registered[signal.id];
    if (definition == null) return;
    final shortcutData = {
      'shortcut': definition.shortcut.toAcceleratorString(),
    };
    switch (signal.kind) {
      case HotkeySignalKind.triggered:
        if (definition.mode != HotkeyMode.trigger) return;
        _events.emit(
          DesktopEvent(
            type: DesktopEventType.hotkeyTriggered,
            id: definition.id,
            data: shortcutData,
          ),
        );
      case HotkeySignalKind.pressed:
        if (definition.mode != HotkeyMode.hold) return;
        if (!_held.add(definition.id)) return;
        _events.emit(
          DesktopEvent(
            type: DesktopEventType.hotkeyPressed,
            id: definition.id,
            data: shortcutData,
          ),
        );
      case HotkeySignalKind.released:
        if (definition.mode != HotkeyMode.hold) return;
        if (!_held.remove(definition.id)) return;
        _events.emit(
          DesktopEvent(
            type: DesktopEventType.hotkeyReleased,
            id: definition.id,
            data: shortcutData,
          ),
        );
    }
  }

  void _releaseHeld(String id, {required String reason}) {
    if (!_held.remove(id)) return;
    final definition = _registered[id] ?? _desired[id];
    _events.emit(
      DesktopEvent(
        type: DesktopEventType.hotkeyReleased,
        id: id,
        data: {
          if (definition != null)
            'shortcut': definition.shortcut.toAcceleratorString(),
          'cancelled': true,
          'reason': reason,
        },
      ),
    );
  }

  void _releaseAllHeld({required String reason}) {
    for (final id in List<String>.of(_held)) {
      _releaseHeld(id, reason: reason);
    }
  }
}
