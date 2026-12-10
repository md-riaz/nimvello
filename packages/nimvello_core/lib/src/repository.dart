/// Contract for a resource repository.
///
/// [T] is the model type and [ID] is the identifier type — use `String` for
/// UUID-keyed resources or `int` for auto-increment IDs.
///
/// > Note: this is a breaking change from the previous single-parameter
/// > `Repository<T>` (which hardcoded `int` ids). Dart has no default
/// > type arguments, so existing implementations must add the id type, e.g.
/// > `implements Repository<UserModel, int>`.
abstract class Repository<T, ID> {
  Future<List<T>> index();
  Future<T> show(ID id);
  Future<T> store(Map<String, dynamic> data);
  Future<T> update(ID id, Map<String, dynamic> data);
  Future<void> destroy(ID id);
}

/// Contract for the remote data source a [Repository] delegates to.
///
/// Mirrors [Repository] so a repository can forward straight through, or
/// adapt/cache around the remote source. [ID] follows the same convention.
abstract class RemoteDataSource<T, ID> {
  Future<List<T>> index();
  Future<T> show(ID id);
  Future<T> store(Map<String, dynamic> data);
  Future<T> update(ID id, Map<String, dynamic> data);
  Future<void> destroy(ID id);
}

typedef NimvelloRepository<T, ID> = Repository<T, ID>;
typedef NimvelloRemoteDataSource<T, ID> = RemoteDataSource<T, ID>;
