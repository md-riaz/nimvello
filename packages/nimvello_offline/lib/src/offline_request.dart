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

  const OfflineRequest({
    required this.id,
    required this.method,
    required this.path,
    required this.createdAt,
    this.data,
    this.userId,
  });

  /// The same write, made by [userId].
  OfflineRequest by(String? userId) => OfflineRequest(
    id: id,
    method: method,
    path: path,
    data: data,
    createdAt: createdAt,
    userId: userId,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'method': method,
    'path': path,
    'data': data,
    'createdAt': createdAt.toIso8601String(),
    'userId': userId,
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
    );
  }
}
