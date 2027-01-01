import 'package:nimvello_http/nimvello_http.dart';

import '../config/config.dart';

/// The shared HTTP client configured by the Nimvello umbrella.
class NimvelloApiService extends ApiHttpClient {
  final NimvelloConfig config;

  /// [session] is the one of its requests, such as
  /// `() => Nimvello.auth.requestSession()`. Without it no token is sent.
  NimvelloApiService({required this.config, super.interceptors, super.session})
    : super(
        baseUrl: config.apiBaseUrl,
        responseConfig: config.response,
        connectTimeout: config.connectTimeout,
        receiveTimeout: config.receiveTimeout,
        sendTimeout: config.sendTimeout,
        trustedOrigins: config.trustedOrigins,
      );
}
