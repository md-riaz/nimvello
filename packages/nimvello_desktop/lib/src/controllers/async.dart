/// Runs actions one after another, in the order they were added. A failed
/// action does not block the ones after it.
final class SerialQueue {
  Future<void> _tail = Future<void>.value();

  /// Completes when everything added so far has finished.
  Future<void> get idle => _tail;

  Future<T> add<T>(Future<T> Function() action) {
    final next = _tail.then((_) => action());
    _tail = next.then((_) {}, onError: (_) {});
    return next;
  }
}

/// For steps whose failure must not stop the ones after them.
Future<void> ignoreErrors(Future<void> Function() body) async {
  try {
    await body();
  } on Object {
    // Teardown continues; there is nobody left to report to.
  }
}
