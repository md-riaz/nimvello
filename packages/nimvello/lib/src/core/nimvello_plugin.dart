import 'package:nimvello_core/nimvello_core.dart';
import 'package:nimvello_http/nimvello_http.dart';

import '../http/nimvello_api_service.dart';

export 'package:nimvello_core/nimvello_core.dart';

/// HTTP integration for plugins using the Nimvello umbrella.
extension NimvelloContextHttp on NimvelloContext {
  void addInterceptor(NimvelloApiInterceptor interceptor) =>
      find<NimvelloApiService>().addInterceptor(interceptor);
}
