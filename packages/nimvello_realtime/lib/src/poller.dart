import 'dart:async';

enum RealtimeTransport { polling }

final class RealtimePage<T> {
  const RealtimePage({
    required this.events,
    required this.nextCursor,
    this.hasMore = false,
  });
  final List<T> events;
  final String? nextCursor;
  final bool hasMore;
}

typedef RealtimeFetch<T> = Future<RealtimePage<T>> Function(String? cursor);
typedef RealtimeAccept<T> = Future<void> Function(T event);
typedef RealtimeReadCursor = Future<String?> Function();
typedef RealtimeWriteCursor = Future<void> Function(String? cursor);

/// Serial cursor poller. The host owns transport, event identity, and durable storage.
final class RealtimePoller<T> {
  // shortcut: remembers 64 cursors; increase if a server repeats cursors after longer page cycles.
  static const _cursorHistoryLimit = 64;

  RealtimePoller({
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

  final RealtimeFetch<T> fetch;
  final RealtimeTransport transport;
  final RealtimeAccept<T> accept;
  final RealtimeReadCursor readCursor;
  final RealtimeWriteCursor writeCursor;
  final Duration interval;
  final Duration maxRetryDelay;
  Timer? _timer;
  bool _online = true, _closed = false, _busy = false;
  bool _pollAgain = false;
  int _failures = 0;
  final _knownCursors = <String?>{};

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
    _pollAgain = false;
    _timer?.cancel();
    _timer = null;
  }

  void resume() {
    if (!_closed) {
      _online = true;
      if (_busy) {
        _pollAgain = true;
        return;
      }
      _schedule(Duration.zero);
    }
  }

  Future<void> poll() async {
    if (_closed || !_online || _busy) return;
    _busy = true;
    var delay = interval;
    final seenCursors = <String?>{};
    try {
      var cursor = await readCursor();
      seenCursors.addAll(_knownCursors);
      seenCursors.add(cursor);
      _trimCursors(seenCursors);
      while (!_closed && _online) {
        final page = await fetch(cursor);
        if ((page.hasMore || page.events.isNotEmpty) &&
            (page.nextCursor == cursor ||
                seenCursors.contains(page.nextCursor))) {
          throw StateError('Polling page did not advance its cursor.');
        }
        for (final event in page.events) {
          if (_closed || !_online) return;
          await accept(event);
        }
        if (_closed || !_online) return;
        if (page.events.isNotEmpty || page.nextCursor != cursor) {
          cursor = page.nextCursor;
          await writeCursor(cursor);
          seenCursors.add(cursor);
          _trimCursors(seenCursors);
        }
        if (!page.hasMore || page.events.isEmpty) break;
      }
      _failures = 0;
      _knownCursors.addAll(seenCursors);
      _trimCursors(_knownCursors);
    } catch (_) {
      _knownCursors.addAll(seenCursors);
      _trimCursors(_knownCursors);
      _failures++;
      delay = retryDelay;
    } finally {
      _busy = false;
      if (!_closed && _online) {
        _schedule(_pollAgain ? Duration.zero : delay);
      }
      _pollAgain = false;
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

  static void _trimCursors(Set<String?> cursors) {
    while (cursors.length > _cursorHistoryLimit) {
      cursors.remove(cursors.first);
    }
  }
}

typedef NimvelloRealtimeTransport = RealtimeTransport;
typedef NimvelloRealtimePage<T> = RealtimePage<T>;
typedef NimvelloRealtimeFetch<T> = RealtimeFetch<T>;
typedef NimvelloRealtimeAccept<T> = RealtimeAccept<T>;
typedef NimvelloRealtimeReadCursor = RealtimeReadCursor;
typedef NimvelloRealtimeWriteCursor = RealtimeWriteCursor;
typedef NimvelloRealtimePoller<T> = RealtimePoller<T>;
