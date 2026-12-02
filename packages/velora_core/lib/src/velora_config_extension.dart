/// Marker base class for typed config extensions.
///
/// Create a subclass to attach custom configuration to [VeloraConfig] without
/// reaching for an untyped `Map`:
///
/// ```dart
/// class AnalyticsConfig extends VeloraConfigExtension {
///   final String apiKey;
///   const AnalyticsConfig({required this.apiKey});
/// }
///
/// final config = VeloraConfig(
///   appName: 'My App',
///   apiBaseUrl: 'https://api.example.com',
///   extensions: [const AnalyticsConfig(apiKey: 'xyz')],
/// );
///
/// // Access anywhere:
/// final analytics = Velora.config.extension<AnalyticsConfig>();
/// ```
abstract class VeloraConfigExtension {
  const VeloraConfigExtension();
}

/// Configuration surface available to plugins without capability dependencies.
abstract interface class VeloraCoreConfig {
  T? extension<T extends VeloraConfigExtension>();
}
