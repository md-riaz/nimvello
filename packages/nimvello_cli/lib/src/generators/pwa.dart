import 'dart:convert';

import 'templates.g.dart';

String generatePwaManifest({
  required String title,
  required String description,
}) {
  final manifest = <String, Object?>{
    'name': title,
    'short_name': title,
    'start_url': '.',
    'display': 'standalone',
    'orientation': 'any',
    'background_color': '#FFFFFF',
    'theme_color': '#111827',
    'description': description,
    'prefer_related_applications': false,
    'categories': <String>['productivity'],
    'icons': <Map<String, Object?>>[
      <String, Object?>{
        'src': 'icons/Icon-192.png',
        'sizes': '192x192',
        'type': 'image/png',
      },
      <String, Object?>{
        'src': 'icons/Icon-512.png',
        'sizes': '512x512',
        'type': 'image/png',
      },
      <String, Object?>{
        'src': 'icons/Icon-maskable-192.png',
        'sizes': '192x192',
        'type': 'image/png',
        'purpose': 'maskable',
      },
      <String, Object?>{
        'src': 'icons/Icon-maskable-512.png',
        'sizes': '512x512',
        'type': 'image/png',
        'purpose': 'maskable',
      },
    ],
  };
  return '${const JsonEncoder.withIndent('    ').convert(manifest)}\n';
}

String generateServiceWorkerRegistration() => '''  <script>
    // Registered by `nimvello make:pwa`: caches the app shell + nimvello_db WASM
    // assets for offline use. See docs/pwa.md.
    if ('serviceWorker' in navigator) {
      window.addEventListener('load', function () {
        navigator.serviceWorker.register('service_worker.js');
      });
    }
  </script>
''';

String generateServiceWorker() => pwaServiceWorkerJs.render();
