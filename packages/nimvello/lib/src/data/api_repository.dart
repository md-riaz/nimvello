import 'package:nimvello_http/nimvello_http.dart';

import '../core/facade.dart';
import 'repository.dart';

/// A [Repository] for a REST resource:
///
/// ```dart
/// class PostsRepository extends ApiRepository<PostsModel, int> {
///   const PostsRepository() : super('/posts', PostsModel.fromJson);
/// }
/// ```
///
/// The second type is that of the record's id: `int`, or `String` for a UUID or a
/// slug. Override a method where the API differs, or add your own.
class ApiRepository<T, ID> implements Repository<T, ID> {
  /// The path of the resource, relative to the API base URL.
  final String endpoint;

  /// Creates a model from one record.
  final T Function(Map<String, dynamic> json) fromJson;

  /// Without [api] the requests go to `Nimvello.api`.
  const ApiRepository(this.endpoint, this.fromJson, {this._api});

  final ApiClient? _api;

  ApiClient get _client => _api ?? Nimvello.api;

  @override
  Future<List<T>> index() async {
    final response = await _client.get<List<T>>(
      endpoint,
      parser: (value) {
        final data = _unwrap(value);
        return data is List ? data.map(parse).toList() : <T>[];
      },
    );
    return response.data!;
  }

  @override
  Future<T> show(ID id) async {
    final response = await _client.get<T>(_path(id), parser: parse);
    return response.data as T;
  }

  @override
  Future<T> store(Map<String, dynamic> data) async {
    final response = await _client.post<T>(endpoint, data: data, parser: parse);
    return response.data as T;
  }

  @override
  Future<T> update(ID id, Map<String, dynamic> data) async {
    final response = await _client.put<T>(_path(id), data: data, parser: parse);
    return response.data as T;
  }

  @override
  Future<void> destroy(ID id) async {
    await _client.delete<Object?>(_path(id));
  }

  String _path(ID id) => '$endpoint/${Uri.encodeComponent('$id')}';

  /// Reads one record, with or without a `data` envelope. Pass it as the
  /// `parser` of a request you add. Throws an [ApiException] when the reply
  /// has no record.
  T parse(Object? value) {
    final data = _unwrap(value);
    if (data is! Map) {
      throw const ApiException(message: 'The reply did not contain a record.');
    }
    return fromJson(Map<String, dynamic>.from(data));
  }

  Object? _unwrap(Object? value) =>
      value is Map && value.containsKey('data') ? value['data'] : value;
}
