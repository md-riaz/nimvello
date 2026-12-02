import 'package:velora_core/velora_core.dart';
import 'package:velora_http/velora_http.dart';

import '../http/velora_api_service.dart';

export 'package:velora_core/velora_core.dart';

/// HTTP integration for plugins using the Velora umbrella.
extension VeloraContextHttp on VeloraContext {
  void addInterceptor(VeloraApiInterceptor interceptor) =>
      find<VeloraApiService>().addInterceptor(interceptor);
}
