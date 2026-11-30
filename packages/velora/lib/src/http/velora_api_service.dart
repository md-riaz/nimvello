import 'package:velora_http/velora_http.dart';
import 'package:velora_storage/velora_storage.dart';

import '../config/velora_config.dart';

/// The shared HTTP client configured by the Velora umbrella.
class VeloraApiService extends VeloraHttpClient {
  final VeloraConfig config;
  final VeloraTokenStore storage;

  VeloraApiService({
    required this.config,
    required this.storage,
    super.interceptors,
  }) : super(
         baseUrl: config.apiBaseUrl,
         responseConfig: config.response,
         readToken: storage.getToken,
       );
}
