/// An immutable record of a write request queued while the device was
/// offline (or the server was unreachable), to be replayed once connectivity
/// is restored.
class OfflineRequest {
  final String id;
  final String method;
  final String path;
  final Object? data;
  final DateTime createdAt;

  /// The `AuthService.userId` of whoever made the write, or `null` for a
  /// guest. Only that user's session may send it. Empty while a user is signed
  /// in whose id isn't known yet.
  final String? userId;

  /// Whether nothing says yet whose write this is: it was saved by a version
  /// that didn't, and the session couldn't be read since. It is not sent.
  final bool ownerUnknown;

  /// Sent as the `Idempotency-Key` header with every attempt of this write, so
  /// that the server applies it only once. The queue makes one when `null`.
  final String? idempotencyKey;

  const OfflineRequest({
    required this.id,
    required this.method,
    required this.path,
    required this.createdAt,
    this.data,
    this.userId,
    this.idempotencyKey,
    this.ownerUnknown = false,
  });

  /// The same write, made by [userId].
  OfflineRequest by(String? userId, {String? idempotencyKey}) => OfflineRequest(
    id: id,
    method: method,
    path: path,
    data: data,
    createdAt: createdAt,
    userId: userId,
    idempotencyKey: idempotencyKey ?? this.idempotencyKey,
  );

  /// The same write, with [idempotencyKey] and no other change.
  OfflineRequest keyed(String idempotencyKey) => OfflineRequest(
    id: id,
    method: method,
    path: path,
    data: data,
    createdAt: createdAt,
    userId: userId,
    ownerUnknown: ownerUnknown,
    idempotencyKey: idempotencyKey,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'method': method,
    'path': path,
    'data': data,
    'createdAt': createdAt.toIso8601String(),
    if (!ownerUnknown) 'userId': userId,
    'idempotencyKey': idempotencyKey,
  };

  factory OfflineRequest.fromJson(Map<String, dynamic> json) {
    return OfflineRequest(
      id: json['id']?.toString() ?? '',
      method: json['method']?.toString() ?? 'POST',
      path: json['path']?.toString() ?? '',
      data: json['data'],
      createdAt:
          DateTime.tryParse(json['createdAt']?.toString() ?? '') ??
          DateTime.now(),
      userId: json['userId']?.toString(),
      ownerUnknown: !json.containsKey('userId'),
      idempotencyKey: json['idempotencyKey']?.toString(),
    );
  }
}
