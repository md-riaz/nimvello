import 'package:nimvello_http/nimvello_http.dart';
import 'package:nimvello_storage/nimvello_storage.dart';

import '../config/nimvello_config.dart';

/// The shared HTTP client configured by the Nimvello umbrella.
class NimvelloApiService extends NimvelloHttpClient {
  final NimvelloConfig config;
  final NimvelloTokenStore storage;

  NimvelloApiService({
    required this.config,
    required this.storage,
    super.interceptors,
  }) : super(
         baseUrl: config.apiBaseUrl,
         responseConfig: config.response,
         readToken: storage.getToken,
       );
}
