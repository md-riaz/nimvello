/// Marker base class for typed config extensions.
///
/// Create a subclass to attach custom configuration to [NimvelloConfig] without
/// reaching for an untyped `Map`:
///
/// ```dart
/// class AnalyticsConfig extends NimvelloConfigExtension {
///   final String apiKey;
///   const AnalyticsConfig({required this.apiKey});
/// }
///
/// final config = NimvelloConfig(
///   appName: 'My App',
///   apiBaseUrl: 'https://api.example.com',
///   extensions: [const AnalyticsConfig(apiKey: 'xyz')],
/// );
///
/// // Access anywhere:
/// final analytics = Nimvello.config.extension<AnalyticsConfig>();
/// ```
abstract class NimvelloConfigExtension {
  const NimvelloConfigExtension();
}

/// Configuration surface available to plugins without capability dependencies.
abstract interface class NimvelloCoreConfig {
  T? extension<T extends NimvelloConfigExtension>();
}
