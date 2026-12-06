/// The set of app environments/flavors `nimvello_env` understands.
///
/// This mirrors Laravel's `APP_ENV` convention (`local`/`staging`/
/// `production`) trimmed to the three flavors Nimvello apps actually ship:
/// [dev], [staging], and [prod].
enum NimvelloEnvironment {
  /// Local development. The default when nothing else is configured.
  dev,

  /// Pre-production / QA.
  staging,

  /// Production.
  prod;

  /// Human-readable label, currently identical to [name].
  String get label => name;

  /// Parses a raw string (e.g. from `--dart-define=NIMVELLO_ENV=...` or a
  /// `.env` file's `APP_ENV` key) into a [NimvelloEnvironment].
  ///
  /// Matching is case-insensitive and accepts common aliases:
  /// - `dev`, `development` → [dev]
  /// - `staging`, `stag` → [staging]
  /// - `prod`, `production` → [prod]
  ///
  /// Anything else — including `null` or an empty string — resolves to
  /// [fallback] (defaults to [dev]).
  static NimvelloEnvironment parse(
    String? raw, {
    NimvelloEnvironment fallback = NimvelloEnvironment.dev,
  }) {
    final value = raw?.trim().toLowerCase();
    if (value == null || value.isEmpty) return fallback;

    switch (value) {
      case 'dev':
      case 'development':
        return NimvelloEnvironment.dev;
      case 'staging':
      case 'stag':
        return NimvelloEnvironment.staging;
      case 'prod':
      case 'production':
        return NimvelloEnvironment.prod;
      default:
        return fallback;
    }
  }
}
