import 'dart:async';

import '../event.dart';
import 'contracts.dart';

/// The event stream. Events that arrive before the first listener are kept and
/// delivered to it; events after disposal are dropped.
final class DesktopEventHub implements DesktopEventSink {
  DesktopEventHub(this._disposal);

  final DisposalState _disposal;

  late final StreamController<DesktopEvent> _events =
      StreamController<DesktopEvent>.broadcast(onListen: _flush);
  final List<DesktopEvent> _pending = [];

  Stream<DesktopEvent> get stream => _events.stream;

  @override
  void emit(DesktopEvent event) {
    if (_disposal.isDisposed) return;
    if (_events.hasListener) {
      _events.add(event);
    } else {
      _pending.add(event);
    }
  }

  void _flush() {
    final pending = List.of(_pending);
    _pending.clear();
    pending.forEach(_events.add);
  }

  Future<void> close() => _events.close();
}
