/// Where a relative database name is stored on native platforms.
///
/// An absolute database path is always used as given, and Web ignores the
/// location because the browser owns the storage there.
enum DbLocation {
  /// The app's private data directory. Use this for databases the user should
  /// never have to see, move, or delete.
  applicationSupport,

  /// The app's documents directory, which is user-visible on desktop. Use this
  /// for databases the user is meant to find or export.
  documents,
}

/// Returns the directory path for a [DbLocation]. Override it in tests, or when
/// an app keeps its data somewhere `path_provider` does not know about.
typedef DbDirectoryResolver = Future<String> Function(DbLocation location);
