import 'auth_user.dart';

class AuthConfig {
  final String loginEndpoint;
  final String logoutEndpoint;
  final String meEndpoint;
  final String logoutRedirectRoute;

  /// Whether a 401 answer to a user-scoped request ends the session and
  /// returns to [logoutRedirectRoute]. On by default.
  ///
  /// Set `false` when your API answers 401 for other reasons than an invalid
  /// token. To exempt single requests, send them with `userScoped: false`.
  /// An interceptor that refreshes the token and retries needs no change: only
  /// a 401 that is still there afterwards counts.
  final bool endSessionOnUnauthorized;

  /// Extracts the bearer token from the login response payload.
  ///
  /// Override when your API uses a different token field name:
  /// ```dart
  /// AuthConfig(
  ///   tokenExtractor: (payload) => payload['jwt']?.toString(),
  /// )
  /// ```
  /// Defaults to checking `token` then `access_token`.
  final String? Function(Map<String, dynamic> payload)? tokenExtractor;

  /// Extracts the user map from the login response payload.
  ///
  /// Override when your API nests the user under a different key:
  /// ```dart
  /// AuthConfig(
  ///   userExtractor: (payload) => payload['account'] as Map<String, dynamic>?,
  /// )
  /// ```
  /// Defaults to reading the `user` key, falling back to the whole payload.
  final Map<String, dynamic>? Function(Map<String, dynamic> payload)?
  userExtractor;

  /// Extracts the user map from the /me endpoint response payload.
  ///
  /// Defaults to reading the `user` key, falling back to the whole payload.
  final Map<String, dynamic>? Function(Map<String, dynamic> payload)?
  meUserExtractor;

  /// Converts the extracted user map into your [Authenticatable] model.
  ///
  /// Required when you own your own user class. If omitted, [AuthUser.fromJson]
  /// is used — sufficient for apps that don't need custom fields.
  ///
  /// ```dart
  /// AuthConfig(userParser: AppUser.fromJson)
  /// ```
  ///
  /// The parser is also called when restoring a persisted session, so it must
  /// be able to round-trip whatever [Authenticatable.toJson] returns.
  final Authenticatable Function(Map<String, dynamic>)? userParser;

  /// Returns what identifies a user, for example a UUID or a phone number.
  /// Things that are kept for a user after their session ended, such as unsent
  /// writes, are only used again when this returns the same value.
  ///
  /// Defaults to `id`, then `uuid`, in [Authenticatable.toJson]. Set it when
  /// your model has neither.
  final Object? Function(Authenticatable user)? userIdExtractor;

  /// Controls how [PermissionService.can] resolves a permission string.
  ///
  /// By default, `can(p)` returns true when `p` appears in
  /// [Authenticatable.permissions]. Override to support other access-control models:
  ///
  /// **Roles only** — admin can do everything, editor has limited access:
  /// ```dart
  /// permissionResolver: (user, permission) {
  ///   if (user.roles.contains('admin')) return true;
  ///   if (user.roles.contains('editor')) {
  ///     return const ['posts.view', 'posts.create'].contains(permission);
  ///   }
  ///   return false;
  /// },
  /// ```
  ///
  /// **Resource permissions only** — no override needed; [Authenticatable.permissions]
  /// can hold any strings your backend returns (`'posts:read'`, `'users:write'`).
  ///
  /// **Hybrid** — permissions first, role wildcard as fallback:
  /// ```dart
  /// permissionResolver: (user, permission) =>
  ///     user.permissions.contains(permission) ||
  ///     user.roles.contains('superadmin'),
  /// ```
  final bool Function(Authenticatable user, String permission)?
  permissionResolver;

  /// Key under which earlier versions stored the auth token. The session now
  /// has keys of its own; this one is read to move an old token there. It is
  /// also the token key of the `StorageService` that `boot()` creates.
  ///
  /// Keep it as it was when you update an app that set it:
  ///
  /// ```dart
  /// AuthConfig(tokenStorageKey: 'com.myapp.auth.token')
  /// ```
  final String tokenStorageKey;

  const AuthConfig({
    this.loginEndpoint = '/auth/login',
    this.logoutEndpoint = '/auth/logout',
    this.meEndpoint = '/auth/me',
    this.logoutRedirectRoute = '/login',
    this.endSessionOnUnauthorized = true,
    this.tokenExtractor,
    this.userExtractor,
    this.meUserExtractor,
    this.userParser,
    this.userIdExtractor,
    this.permissionResolver,
    this.tokenStorageKey = 'velora.auth.token',
  });
}
