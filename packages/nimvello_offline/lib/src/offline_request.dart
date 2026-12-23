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
  /// guest. Only that user's session may send it.
  final String? userId;

  /// Whether the server rejected the session that sent this write.
  final bool rejected;

  const OfflineRequest({
    required this.id,
    required this.method,
    required this.path,
    required this.createdAt,
    this.data,
    this.userId,
    this.rejected = false,
  });

  OfflineRequest copyWith({String? userId, bool? rejected}) => OfflineRequest(
    id: id,
    method: method,
    path: path,
    data: data,
    createdAt: createdAt,
    userId: userId ?? this.userId,
    rejected: rejected ?? this.rejected,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'method': method,
    'path': path,
    'data': data,
    'createdAt': createdAt.toIso8601String(),
    'userId': userId,
    if (rejected) 'rejected': true,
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
      rejected: json['rejected'] == true,
    );
  }
}
