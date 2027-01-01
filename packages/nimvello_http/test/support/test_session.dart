import 'package:nimvello_http/nimvello_http.dart';

/// A session whose token and answers a test sets.
class TestSession implements RequestSession {
  TestSession([this.token]);

  /// A session whose token is read by [read].
  TestSession.reading(this.read);

  String? token;
  Future<String?> Function()? read;

  /// The tokens that were rejected.
  final rejected = <String>[];

  /// What [reject] answers.
  bool over = true;

  @override
  bool hasEnded = false;

  @override
  Future<String?> credential() async => hasEnded ? null : await _read();

  Future<String?> _read() async => read == null ? token : await read!();

  @override
  Future<bool> reject(String credential) async {
    rejected.add(credential);
    return over;
  }
}
