import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello_http/nimvello_http.dart';

void main() {
  test(
    'standalone client reads a fresh token and unwraps its response',
    () async {
      var currentToken = 'first';
      final authorization = <Object?>[];
      final hosts = <String>[];
      final client = ApiHttpClient(
        baseUrl: 'https://example.invalid',
        readToken: () async => currentToken,
        responseConfig: const ResponseConfig(
          successKey: 'ok',
          dataKey: 'payload',
        ),
      );
      addTearDown(client.dio.close);
      client.dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            hosts.add(options.uri.host);
            authorization.add(options.headers['Authorization']);
            handler.resolve(
              Response<Object?>(
                requestOptions: options,
                statusCode: 200,
                data: {'ok': true, 'payload': 42},
              ),
            );
          },
        ),
      );

      final response = await client.get<int>(
        '/value',
        parser: (json) => json as int,
      );
      expect(response.success, isTrue);
      expect(response.data, 42);
      currentToken = 'second';
      await client.get<int>('/value', parser: (json) => json as int);
      expect(authorization, ['Bearer first', 'Bearer second']);
      expect(hosts, ['example.invalid', 'example.invalid']);
    },
  );
}
