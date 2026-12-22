import 'dart:convert';

import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

/// The Git repository a running CLI was installed from. A new app takes its
/// Nimvello packages from the same place, so it needs no checkout.
class NimvelloGitSource {
  final String url;

  /// The branch or tag given at activation, or `null` for the default branch.
  final String? ref;

  /// Directory of the packages inside the repository, e.g. `packages`.
  final String packages;

  const NimvelloGitSource({
    required this.url,
    required this.packages,
    this.ref,
  });

  /// The `pubspec.yaml` entry of [package], indented for a dependency block.
  String dependency(String package) => [
    '  $package:',
    '    git:',
    '      url: $url',
    if (ref != null) '      ref: ${jsonEncode(ref)}',
    '      path: ${p.posix.join(packages, package)}',
  ].join('\n');
}

/// Reads the Git source of `nimvello_cli` from [lockfile], the `pubspec.lock`
/// that pub writes for an activated tool or for an app. Returns `null` when
/// `nimvello_cli` is not in it or came from somewhere else, such as pub.dev.
NimvelloGitSource? nimvelloGitSource(String lockfile) {
  final Object? lock;
  try {
    lock = loadYaml(lockfile);
  } on YamlException {
    return null;
  }
  if (lock case {
    'packages': {
      'nimvello_cli': {
        'source': 'git',
        'description': {
          'url': final String url,
          'path': final String path,
          'ref': final String ref,
        },
      },
    },
  }) {
    final uri = Uri.tryParse(url);
    // A URL without a scheme is an SSH address (git@host:repo) or a path that
    // is relative to the lockfile. A new app elsewhere can't use the latter.
    final scheme = uri != null && uri.hasScheme ? uri.scheme : null;
    if (scheme == null && !url.contains('@')) return null;
    final web = scheme == 'https' || scheme == 'http';
    return NimvelloGitSource(
      // An access token must not end up in a file that gets committed.
      url: web && uri!.userInfo.isNotEmpty
          ? uri.replace(userInfo: '').toString()
          : url,
      ref: ref == 'HEAD' ? null : ref,
      packages: p.posix.dirname(path),
    );
  }
  return null;
}
