import 'dart:async';

enum VeloraRealtimeTransport { polling }

final class VeloraRealtimePage<T> {
  const VeloraRealtimePage({
    required this.events,
    required this.nextCursor,
    this.hasMore = false,
  });
  final List<T> events;
  final String? nextCursor;
  final bool hasMore;
}

typedef VeloraRealtimeFetch<T> = Future<VeloraRealtimePage<T>> Function(
  String? cursor,
);
typedef VeloraRealtimeAccept<T> = Future<void> Function(T event);
typedef VeloraRealtimeReadCursor = Future<String?> Function();
typedef VeloraRealtimeWriteCursor = Future<void> Function(String? cursor);

/// Serial cursor poller. The host owns transport, event identity, and durable storage.
final class VeloraRealtimePoller<T> {
  VeloraRealtimePoller({
    required this.transport,
    required this.fetch,
    required this.accept,
    required this.readCursor,
    required this.writeCursor,
    this.interval = const Duration(seconds: 5),
    this.maxRetryDelay = const Duration(minutes: 1),
  }) {
    if (interval <= Duration.zero || maxRetryDelay <= Duration.zero) {
      throw ArgumentError('Polling durations must be positive.');
    }
  }

  final VeloraRealtimeFetch<T> fetch;
  final VeloraRealtimeTransport transport;
  final VeloraRealtimeAccept<T> accept;
  final VeloraRealtimeReadCursor readCursor;
  final VeloraRealtimeWriteCursor writeCursor;
  final Duration interval;
  final Duration maxRetryDelay;
  Timer? _timer;
  bool _online = true, _closed = false, _busy = false;
  int _failures = 0;

  bool get isRunning => !_closed;
  bool get isPolling => _busy;
  Duration get retryDelay {
    var delay = interval > maxRetryDelay ? maxRetryDelay : interval;
    for (var i = 1; i < _failures && delay < maxRetryDelay; i++) {
      delay = delay.inMilliseconds > maxRetryDelay.inMilliseconds ~/ 2
          ? maxRetryDelay
          : Duration(milliseconds: delay.inMilliseconds * 2);
    }
    return delay;
  }

  void start() {
    if (!_closed && _online) _schedule(Duration.zero);
  }

  void offline() {
    _online = false;
    _timer?.cancel();
    _timer = null;
  }

  void resume() {
    if (!_closed) {
      _online = true;
      _schedule(Duration.zero);
    }
  }

  Future<void> poll() async {
    if (_closed || !_online || _busy) return;
    _busy = true;
    var delay = interval;
    try {
      var cursor = await readCursor();
      while (!_closed && _online) {
        final page = await fetch(cursor);
        for (final event in page.events) {
          if (_closed || !_online) return;
          await accept(event);
        }
        if (_closed || !_online) return;
        if (page.events.isNotEmpty) {
          cursor = page.nextCursor;
          await writeCursor(cursor);
        }
        if (!page.hasMore || page.events.isEmpty) break;
      }
      _failures = 0;
    } catch (_) {
      _failures++;
      delay = retryDelay;
    } finally {
      _busy = false;
      if (!_closed && _online) _schedule(delay);
    }
  }

  void close() {
    _closed = true;
    _timer?.cancel();
    _timer = null;
  }

  void _schedule(Duration delay) {
    _timer?.cancel();
    _timer = Timer(delay, () {
      _timer = null;
      unawaited(poll());
    });
  }
}
