import '../core/facade.dart';
import 'repository.dart';

/// A [Repository] for a REST resource, such as a Laravel `apiResource` route:
///
/// ```dart
/// class PostsRepository extends ApiRepository<PostsModel> {
///   const PostsRepository() : super('/posts', PostsModel.fromJson);
/// }
/// ```
///
/// Override a method where the API differs, or add your own.
class ApiRepository<T> implements Repository<T, int> {
  /// The path of the resource, relative to the API base URL.
  final String endpoint;

  /// Creates a model from one record.
  final T Function(Map<String, dynamic> json) fromJson;

  const ApiRepository(this.endpoint, this.fromJson);

  @override
  Future<List<T>> index() async {
    final response = await Nimvello.api.get<List<T>>(
      endpoint,
      parser: (value) {
        final data = _unwrap(value);
        return data is List ? data.map(parse).toList() : <T>[];
      },
    );
    return response.data!;
  }

  @override
  Future<T> show(int id) async {
    final response = await Nimvello.api.get<T>('$endpoint/$id', parser: parse);
    return response.data as T;
  }

  @override
  Future<T> store(Map<String, dynamic> data) async {
    final response = await Nimvello.api.post<T>(
      endpoint,
      data: data,
      parser: parse,
    );
    return response.data as T;
  }

  @override
  Future<T> update(int id, Map<String, dynamic> data) async {
    final response = await Nimvello.api.put<T>(
      '$endpoint/$id',
      data: data,
      parser: parse,
    );
    return response.data as T;
  }

  @override
  Future<void> destroy(int id) async {
    await Nimvello.api.delete<Object?>('$endpoint/$id');
  }

  /// Reads one record, with or without a `data` envelope. Pass it as the
  /// `parser` of a request you add.
  T parse(Object? value) {
    final data = _unwrap(value);
    return fromJson(data is Map ? Map<String, dynamic>.from(data) : {});
  }

  Object? _unwrap(Object? value) =>
      value is Map && value.containsKey('data') ? value['data'] : value;
}
