import 'package:nimvello_http/nimvello_http.dart';
import 'package:nimvello_storage/nimvello_storage.dart';

import '../config/config.dart';

/// The shared HTTP client configured by the Nimvello umbrella.
class NimvelloApiService extends ApiHttpClient {
  final NimvelloConfig config;
  final TokenStore storage;

  NimvelloApiService({
    required this.config,
    required this.storage,
    super.interceptors,
    bool sendToken = true,
    Future<String?> Function()? readToken,
  }) : super(
         baseUrl: config.apiBaseUrl,
         responseConfig: config.response,
         connectTimeout: config.connectTimeout,
         receiveTimeout: config.receiveTimeout,
         sendTimeout: config.sendTimeout,
         trustedOrigins: config.trustedOrigins,
         readToken: sendToken ? readToken ?? storage.getToken : null,
       );
}
