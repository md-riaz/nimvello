/// Whether an [OutboxEntry] still waits to be sent, or the server refused it.
enum OutboxState { pending, failed }

/// A write for the server.
final class OutboxOp {
  const OutboxOp(
    this.method,
    this.path, {
    this.body,
    this.record,
    this.userScoped = true,
  });

  const OutboxOp.post(
    String path, {
    Object? body,
    String? record,
    bool userScoped = true,
  }) : this('POST', path, body: body, record: record, userScoped: userScoped);

  const OutboxOp.put(
    String path, {
    Object? body,
    String? record,
    bool userScoped = true,
  }) : this('PUT', path, body: body, record: record, userScoped: userScoped);

  const OutboxOp.patch(
    String path, {
    Object? body,
    String? record,
    bool userScoped = true,
  }) : this('PATCH', path, body: body, record: record, userScoped: userScoped);

  const OutboxOp.delete(
    String path, {
    Object? body,
    String? record,
    bool userScoped = true,
  }) : this('DELETE', path, body: body, record: record, userScoped: userScoped);

  /// `POST`, `PUT`, `PATCH` or `DELETE`.
  final String method;
  final String path;

  /// A JSON value. It is stored as plain text on the device, so it must not
  /// carry a password or a token.
  final Object? body;

  /// The local record that the write changes, as `"<table>/<primary key>"`.
  /// Writes of one record are sent in order, and a refused one holds the later
  /// ones back. See `OfflineFirstRepository.record`.
  final String? record;

  /// `false` sends the write without the session's token.
  final bool userScoped;
}

/// Why the server refused a write.
final class OutboxFailure {
  const OutboxFailure({
    required this.message,
    this.status,
    this.errors = const {},
  });

  final int? status;
  final String message;

  /// The messages of each refused field.
  final Map<String, List<String>> errors;

  @override
  String toString() => message;
}

/// A write of the outbox that the server hasn't accepted.
final class OutboxEntry {
  const OutboxEntry({
    required this.id,
    required this.op,
    required this.state,
    required this.createdAt,
    this.failure,
  });

  /// Sent as the `Idempotency-Key` header with every attempt.
  final String id;
  final OutboxOp op;
  final OutboxState state;

  /// Set when [state] is [OutboxState.failed].
  final OutboxFailure? failure;
  final DateTime createdAt;
}

/// Thrown by `Outbox.commit` when the session is ending or has ended: nothing
/// was written.
final class OutboxClosedException implements Exception {
  const OutboxClosedException();

  @override
  String toString() => 'The session ended, so nothing was written.';
}
