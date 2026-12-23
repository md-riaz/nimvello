/// Version-aware lookup behind `nimvello manifest`, `search`, `component`, and
/// `docs`: project resolution, registries, JSON envelopes, and error codes.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../nimvello_cli.dart';

/// Version of the JSON envelope every `--json` command prints. Bumped only
/// for a breaking change to the envelope or to a documented `data` shape.
const nimvelloApiVersion = 1;

/// A stable, machine-readable failure code. Integrations branch on [code],
/// never on the message text.
class NimvelloErrorCode {
  final String code;

  /// When the CLI reports this code, used in generated docs.
  final String meaning;

  const NimvelloErrorCode(this.code, this.meaning);

  static const unknownCommand = NimvelloErrorCode(
    'ERR_UNKNOWN_COMMAND',
    'The first argument is not a Nimvello command.',
  );
  static const unknownComponent = NimvelloErrorCode(
    'ERR_UNKNOWN_COMPONENT',
    'No `nimvello_flutter_ui` export has that name in the installed version.',
  );
  static const unknownDocsTopic = NimvelloErrorCode(
    'ERR_UNKNOWN_DOCS_TOPIC',
    'No documentation topic has that id.',
  );
  static const unknownTemplate = NimvelloErrorCode(
    'ERR_UNKNOWN_TEMPLATE',
    'No template has that id.',
  );
  static const templateConflict = NimvelloErrorCode(
    'ERR_TEMPLATE_CONFLICT',
    'A template output already exists.',
  );
  static const invalidArgument = NimvelloErrorCode(
    'ERR_INVALID_ARGUMENT',
    'A required argument is missing, or an option or its value is not '
        'accepted.',
  );
  static const projectRequired = NimvelloErrorCode(
    'ERR_PROJECT_REQUIRED',
    'The command needs a resolved Dart project: a `pubspec.yaml` and '
        '`.dart_tool/package_config.json` in the current directory or a '
        'parent.',
  );
  static const packageNotInstalled = NimvelloErrorCode(
    'ERR_PACKAGE_NOT_INSTALLED',
    'The project does not resolve the package the answer comes from.',
  );
  static const invalidRegistry = NimvelloErrorCode(
    'ERR_INVALID_REGISTRY',
    'The installed package\'s registry or a registered source file is '
        'missing or malformed.',
  );

  /// Every code the CLI can report.
  static const all = <NimvelloErrorCode>[
    unknownCommand,
    unknownComponent,
    unknownDocsTopic,
    unknownTemplate,
    templateConflict,
    invalidArgument,
    projectRequired,
    packageNotInstalled,
    invalidRegistry,
  ];
}

/// A suggested alternative attached to an error.
class NimvelloSuggestion {
  final String name;
  final String reason;

  const NimvelloSuggestion(this.name, this.reason);

  Map<String, Object?> toJson() => {'name': name, 'reason': reason};
}

/// A failure with a stable [code], thrown by the discovery commands.
class NimvelloCliError implements Exception {
  final NimvelloErrorCode code;
  final String message;
  final List<NimvelloSuggestion> suggestions;

  const NimvelloCliError(
    this.code,
    this.message, {
    this.suggestions = const [],
  });

  @override
  String toString() => '${code.code}: $message';
}

/// Every `type` a successful `--json` envelope can carry.
const nimvelloOutputTypes = <String>[
  'manifest',
  'search.results',
  'component.list',
  'component.detail',
  'docs.list',
  'docs.page',
  'template.list',
  'template.detail',
  'package.list',
  'package.detail',
  'doctor.summary',
];

/// A documentation page `nimvello docs <topic>` can serve.
class NimvelloDocsTopic {
  final String id;
  final String title;

  /// Repo-relative path of the page.
  final String path;

  const NimvelloDocsTopic(this.id, this.title, this.path);

  Map<String, Object?> toJson() => {'id': id, 'title': title, 'path': path};
}

/// Topics served by `nimvello docs`, in listing order.
const nimvelloDocsTopics = <NimvelloDocsTopic>[
  NimvelloDocsTopic(
    'getting-started',
    'Install and boot',
    'docs/getting-started.md',
  ),
  NimvelloDocsTopic(
    'architecture',
    'Architecture, state ownership, and GetX',
    'docs/architecture.md',
  ),
  NimvelloDocsTopic(
    'boundary',
    'Framework / app boundary',
    'docs/framework-app-boundary.md',
  ),
  NimvelloDocsTopic('auth', 'Auth and logout safety', 'docs/auth.md'),
  NimvelloDocsTopic('api-client', 'API client', 'docs/api-client.md'),
  NimvelloDocsTopic('forms', 'Forms and validation', 'docs/forms.md'),
  NimvelloDocsTopic('permissions', 'Permissions', 'docs/permissions.md'),
  NimvelloDocsTopic('notifications', 'Notifications', 'docs/notifications.md'),
  NimvelloDocsTopic('localization', 'Localization', 'docs/localization.md'),
  NimvelloDocsTopic('scaffolding', 'Generated modules', 'docs/scaffolding.md'),
  NimvelloDocsTopic(
    'plugins',
    'Plugins and package authoring',
    'docs/plugins.md',
  ),
  NimvelloDocsTopic('pwa', 'Web and PWA', 'docs/pwa.md'),
  NimvelloDocsTopic('offline', 'Offline data', 'docs/packages/offline.md'),
  NimvelloDocsTopic('db', 'Local database', 'docs/packages/db.md'),
  NimvelloDocsTopic('env', 'Environment config', 'docs/packages/env.md'),
  NimvelloDocsTopic(
    'ui',
    'Theming, components, accessibility, and responsive layout',
    'docs/packages/ui.md',
  ),
  NimvelloDocsTopic('commands', 'CLI commands', 'docs/commands.md'),
  NimvelloDocsTopic(
    'agents',
    'Agent tooling and JSON contracts',
    'docs/agent-tooling.md',
  ),
  NimvelloDocsTopic(
    'desktop',
    'Desktop lifecycle: close-to-tray, single instance, auto-start',
    'docs/packages/desktop.md',
  ),
  NimvelloDocsTopic('toolchain', 'Toolchain baseline', 'docs/toolchain.md'),
];

/// Where the hosted documentation lives. It describes the latest version,
/// which may differ from the packages a project has installed.
const nimvelloDocsSiteUrl = 'https://md-riaz.github.io/nimvello/';

/// A package the current project resolves.
class NimvelloResolvedPackage {
  final String name;

  /// Absolute path of the package root.
  final String root;

  /// The `version:` in the package's own `pubspec.yaml`, if readable.
  final String? version;

  const NimvelloResolvedPackage(this.name, this.root, this.version);
}

/// The Dart project a command runs in, as resolved by `pub get`.
class NimvelloProject {
  /// Directory holding the project's `pubspec.yaml`.
  final String root;

  /// Every resolved package, by name.
  final Map<String, NimvelloResolvedPackage> packages;

  const NimvelloProject(this.root, this.packages);

  /// Whether [name] is a package from the Nimvello repository (as opposed to
  /// the app itself or a third-party package that happens to share the
  /// prefix).
  static bool isNimvelloPackage(String name) =>
      name == 'nimvello' ||
      name == 'nimvello_cli' ||
      name == 'nimvello_lints' ||
      nimvelloPackageCatalog.containsKey(name);

  /// Resolved Nimvello packages and their versions.
  Map<String, String?> get nimvelloVersions => {
    for (final pkg in packages.values)
      if (isNimvelloPackage(pkg.name)) pkg.name: pkg.version,
  };

  /// Absolute path of the documentation page at repo-relative [path], or
  /// `null` when the installed packages do not carry the docs. The hosted CLI
  /// carries the guides for its release; a checkout keeps them at its root.
  String? docsFile(String path) {
    final cli = packages['nimvello_cli'];
    if (cli != null) {
      final bundled = File(
        p.joinAll([cli.root, 'doc', ...p.split(path).skip(1)]),
      );
      if (bundled.existsSync()) return bundled.path;
    }
    for (final pkg in packages.values) {
      if (!isNimvelloPackage(pkg.name)) continue;
      final file = File(p.normalize(p.join(pkg.root, '..', '..', path)));
      if (file.existsSync()) return file.path;
    }
    return null;
  }

  /// Finds the project containing [start]: the nearest `pubspec.yaml`, and
  /// the nearest `.dart_tool/package_config.json` at or above it (a pub
  /// workspace keeps one at the workspace root). Returns `null` when there is
  /// no `pubspec.yaml`; throws [NimvelloCliError] when the project has not been
  /// resolved or its package config is unreadable.
  static NimvelloProject? find(String start) {
    String? root;
    String? config;
    var dir = p.normalize(p.absolute(start));
    while (true) {
      if (root == null && File(p.join(dir, 'pubspec.yaml')).existsSync()) {
        root = dir;
      }
      if (root != null) {
        final candidate = p.join(dir, '.dart_tool', 'package_config.json');
        if (File(candidate).existsSync()) {
          config = candidate;
          break;
        }
      }
      final parent = p.dirname(dir);
      if (parent == dir) break;
      dir = parent;
    }
    if (root == null) return null;
    if (config == null) {
      throw NimvelloCliError(
        NimvelloErrorCode.projectRequired,
        'No .dart_tool/package_config.json for $root. '
        'Run `flutter pub get` first.',
      );
    }

    final packages = <String, NimvelloResolvedPackage>{};
    try {
      final json = jsonDecode(File(config).readAsStringSync()) as Map;
      final base = Uri.directory(p.dirname(config));
      for (final entry in (json['packages'] as List).cast<Map>()) {
        final name = entry['name'] as String;
        var rootUri = entry['rootUri'] as String;
        if (!rootUri.endsWith('/')) rootUri = '$rootUri/';
        final pkgRoot = p.normalize(base.resolve(rootUri).toFilePath());
        packages[name] = NimvelloResolvedPackage(
          name,
          pkgRoot,
          _pubspecVersion(pkgRoot),
        );
      }
    } on Object catch (error) {
      throw NimvelloCliError(
        NimvelloErrorCode.projectRequired,
        'Could not read $config ($error). Run `flutter pub get` again.',
      );
    }
    return NimvelloProject(root, packages);
  }
}

String? _pubspecVersion(String packageRoot) {
  final file = File(p.join(packageRoot, 'pubspec.yaml'));
  if (!file.existsSync()) return null;
  return RegExp(
    r'^version:\s*(\S+)',
    multiLine: true,
  ).firstMatch(file.readAsStringSync())?.group(1);
}

/// The `meta` object of a JSON envelope: which versions produced the answer.
Map<String, Object?> nimvelloAnswerMeta(NimvelloProject? project) => {
  'answeredBy': {
    'cli': nimvelloCliVersion,
    'project': project != null,
    'packages': project?.nimvelloVersions ?? <String, String?>{},
  },
};

/// A successful JSON envelope.
Map<String, Object?> nimvelloEnvelope(
  String type,
  Object? data,
  NimvelloProject? project,
) {
  assert(nimvelloOutputTypes.contains(type), 'unregistered output type $type');
  return {
    'apiVersion': nimvelloApiVersion,
    'type': type,
    'data': data,
    'meta': nimvelloAnswerMeta(project),
  };
}

/// A failed JSON envelope.
Map<String, Object?> nimvelloErrorEnvelope(NimvelloCliError error) => {
  'apiVersion': nimvelloApiVersion,
  'error': error.message,
  'code': error.code.code,
  'suggestions': [for (final s in error.suggestions) s.toJson()],
};

/// One `nimvello_flutter_ui` export registered in the installed `components.json`.
class NimvelloComponent {
  final String name;

  /// Path of the declaring file, relative to the package's `lib/`.
  final String file;
  final int layer;
  final String category;
  final Map<String, List<String>> guidance;

  const NimvelloComponent(
    this.name,
    this.file,
    this.layer,
    this.category, {
    this.guidance = const {},
  });
}

/// The installed `nimvello_flutter_ui`: its registry and declaration sources.
class NimvelloUiCatalog {
  final NimvelloResolvedPackage package;
  final List<NimvelloComponent> components;
  final Map<String, String> _sources = {};

  NimvelloUiCatalog._(this.package, this.components);

  static const importLine =
      "import 'package:nimvello_flutter_ui/nimvello_flutter_ui.dart';";

  /// Loads the registry of the `nimvello_flutter_ui` that [project] resolves.
  static NimvelloUiCatalog load(NimvelloProject? project) {
    if (project == null) {
      throw const NimvelloCliError(
        NimvelloErrorCode.projectRequired,
        'Run this inside a Flutter project so the answer matches its '
        'installed nimvello_flutter_ui.',
      );
    }
    final package = project.packages['nimvello_flutter_ui'];
    if (package == null) {
      throw const NimvelloCliError(
        NimvelloErrorCode.packageNotInstalled,
        'This project does not depend on nimvello_flutter_ui. '
        'Add it with `nimvello install nimvello_flutter_ui`, then run `flutter pub get`.',
      );
    }
    final file = File(p.join(package.root, 'components.json'));
    if (!file.existsSync()) {
      throw NimvelloCliError(
        NimvelloErrorCode.invalidRegistry,
        'The installed nimvello_flutter_ui ${package.version ?? ''} has no '
        'components.json (${file.path}).',
      );
    }
    try {
      final json = jsonDecode(file.readAsStringSync()) as Map;
      final components = <NimvelloComponent>[
        for (final layer in (json['layers'] as List).cast<Map>())
          for (final c in (layer['components'] as List).cast<Map>())
            NimvelloComponent(
              c['name'] as String,
              c['file'] as String,
              layer['layer'] as int,
              layer['title'] as String,
              guidance: {
                for (final entry in ((c['guidance'] as Map?) ?? {}).entries)
                  entry.key as String: List<String>.from(entry.value as List),
              },
            ),
      ];
      return NimvelloUiCatalog._(package, components);
    } on Object catch (error) {
      throw NimvelloCliError(
        NimvelloErrorCode.invalidRegistry,
        '${file.path} is malformed: $error',
      );
    }
  }

  /// The component named [name], matched case-insensitively and with or
  /// without the `Nimvello` prefix.
  NimvelloComponent find(String name) {
    final wanted = _normalize(name);
    for (final c in components) {
      final n = _normalize(c.name);
      if (n == wanted || n == 'nimvello$wanted') return c;
    }
    throw NimvelloCliError(
      NimvelloErrorCode.unknownComponent,
      'No component named $name in nimvello_flutter_ui ${package.version ?? ''}'
          .trimRight(),
      suggestions: suggestNames(name, components.map((c) => c.name)),
    );
  }

  /// Absolute path of the file declaring [component].
  String sourcePath(NimvelloComponent component) =>
      p.join(package.root, 'lib', component.file);

  /// The parsed declaration of [component].
  DartDeclaration declaration(NimvelloComponent component) {
    final path = sourcePath(component);
    final source = _sources.putIfAbsent(path, () {
      final file = File(path);
      if (!file.existsSync()) {
        throw NimvelloCliError(
          NimvelloErrorCode.invalidRegistry,
          'components.json registers ${component.name} in '
          '${component.file}, which the installed nimvello_flutter_ui does not have.',
        );
      }
      return file.readAsStringSync();
    });
    final declaration = scanDeclaration(source, component.name);
    if (declaration == null) {
      throw NimvelloCliError(
        NimvelloErrorCode.invalidRegistry,
        '${component.file} does not declare ${component.name}.',
      );
    }
    return declaration;
  }

  /// One-line entry for listings and search.
  Map<String, Object?> brief(NimvelloComponent component) => {
    'name': component.name,
    'kind': declaration(component).kind,
    'category': component.category,
    'summary': declaration(component).summary,
  };

  /// Full description of [component]. With [full] false, per-parameter and
  /// per-value documentation and the long description are left out.
  Map<String, Object?> detail(NimvelloComponent component, {bool full = true}) {
    final d = declaration(component);
    return {
      'name': component.name,
      'kind': d.kind,
      'package': 'nimvello_flutter_ui',
      'import': importLine,
      'layer': component.layer,
      'category': component.category,
      'source': p.posix.join('lib', component.file),
      'summary': d.summary,
      if (component.guidance.isNotEmpty) 'guidance': component.guidance,
      if (full) 'documentation': d.documentation,
      if (d.on != null) 'on': d.on,
      if (d.constructors.isNotEmpty)
        'constructors': [for (final c in d.constructors) c.toJson(full: full)],
      if (d.signature != null) 'function': d.signature!.toJson(full: full),
      if (d.staticMethods.isNotEmpty)
        'staticMethods': [
          for (final m in d.staticMethods) m.toJson(full: full),
        ],
      if (d.values.isNotEmpty)
        'values': [
          for (final v in d.values)
            {'name': v.name, if (full) 'documentation': v.documentation},
        ],
      if (d.members.isNotEmpty) 'members': d.members,
    };
  }
}

String _normalize(String value) =>
    value.toLowerCase().replaceAll(RegExp('[^a-z0-9]'), '');

List<String> _tokens(String value) => value
    .replaceAllMapped(RegExp('([a-z0-9])([A-Z])'), (m) => '${m[1]} ${m[2]}')
    .toLowerCase()
    .split(RegExp('[^a-z0-9]+'))
    .where((t) => t.isNotEmpty)
    .toList();

int _editDistance(String a, String b) {
  var previous = List<int>.generate(b.length + 1, (i) => i);
  for (var i = 1; i <= a.length; i++) {
    final current = List<int>.filled(b.length + 1, i);
    for (var j = 1; j <= b.length; j++) {
      final substitution = previous[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1);
      final insertion = current[j - 1] + 1;
      final deletion = previous[j] + 1;
      current[j] = [
        substitution,
        insertion,
        deletion,
      ].reduce((x, y) => x < y ? x : y);
    }
    previous = current;
  }
  return previous[b.length];
}

/// How well [name] matches [query] by name alone: 100 exact, 90 prefix, 80
/// substring, 70 every query word present, 30 a likely misspelling, 0 none.
/// A leading `nimvello` is ignored on both sides.
int _nameScore(String query, String name) {
  String strip(String s) =>
      s.startsWith('nimvello') && s.length > 6 ? s.substring(6) : s;
  final q = strip(_normalize(query));
  final n = strip(_normalize(name));
  if (q.isEmpty || n.isEmpty) return 0;
  if (n == q) return 100;
  if (n.startsWith(q)) return 90;
  if (n.contains(q)) return 80;
  final words = _tokens(query).where((t) => t != 'nimvello').toList();
  if (words.length > 1 && words.every(n.contains)) return 70;
  final allowed = q.length <= 4 ? 1 : (q.length <= 8 ? 2 : 3);
  if (_editDistance(q, n) <= allowed) return 30;
  return 0;
}

/// Up to [limit] of [candidates] that [name] most likely meant.
List<NimvelloSuggestion> suggestNames(
  String name,
  Iterable<String> candidates, {
  int limit = 3,
}) {
  final scored = <(int, String)>[
    for (final c in candidates)
      if (_nameScore(name, c) > 0) (_nameScore(name, c), c),
  ]..sort((a, b) => b.$1 != a.$1 ? b.$1.compareTo(a.$1) : a.$2.compareTo(b.$2));
  return [
    for (final (score, candidate) in scored.take(limit))
      NimvelloSuggestion(
        candidate,
        score >= 80 ? 'name match' : 'similar name',
      ),
  ];
}

/// The kinds of entry `nimvello search` covers, as accepted by `--type`.
const nimvelloSearchTypes = <String>[
  'component',
  'template',
  'docs',
  'package',
  'command',
];

/// One search result.
class NimvelloSearchHit {
  final String type;
  final String name;
  final String summary;
  final int score;

  /// `name` when the name matched, `description` when only the summary did,
  /// `similar name` for a likely misspelling.
  final String reason;

  const NimvelloSearchHit(
    this.type,
    this.name,
    this.summary,
    this.score,
    this.reason,
  );

  Map<String, Object?> toJson() => {
    'type': type,
    'name': name,
    'summary': summary,
    'score': score,
    'reason': reason,
  };
}

/// Searches components (when [catalog] is given), docs topics, installable
/// packages, and commands. Results are ordered by score, then name.
List<NimvelloSearchHit> nimvelloSearch(
  String query, {
  NimvelloUiCatalog? catalog,
  Set<String>? types,
  int limit = 10,
}) {
  final words = _tokens(query).where((t) => t != 'nimvello').toList();
  final hits = <NimvelloSearchHit>[];

  void consider(String type, String name, String summary, [String extra = '']) {
    if (types != null && !types.contains(type)) return;
    var score = _nameScore(query, name);
    var reason = score == 30 ? 'similar name' : 'name';
    if (score < 70 && words.isNotEmpty) {
      final text = '$summary $extra'.toLowerCase();
      if (words.every(text.contains)) {
        score = 40;
        reason = 'description';
      }
    }
    if (score > 0) {
      hits.add(NimvelloSearchHit(type, name, summary, score, reason));
    }
  }

  if (catalog != null) {
    for (final c in catalog.components) {
      consider('component', c.name, catalog.declaration(c).summary, c.category);
    }
  }
  for (final template in nimvelloTemplates) {
    consider('template', template.id, template.description, template.title);
  }
  for (final topic in nimvelloDocsTopics) {
    consider('docs', topic.id, topic.title);
  }
  for (final pkg in nimvelloPackageCatalog.values) {
    consider('package', pkg.name, pkg.summary);
  }
  for (final command in nimvelloCommands) {
    consider('command', command.name, command.summary);
  }

  hits.sort(
    (a, b) => b.score != a.score
        ? b.score.compareTo(a.score)
        : a.name.compareTo(b.name),
  );
  return hits.take(limit).toList();
}

/// The `data` of `nimvello manifest --json`.
Map<String, Object?> nimvelloManifest({NimvelloUiCatalog? catalog}) => {
  'cli': {'name': nimvelloCliName, 'version': nimvelloCliVersion},
  'apiVersion': nimvelloApiVersion,
  'minimumSdk': {
    'dart': nimvelloMinDartVersion,
    'flutter': nimvelloMinFlutterVersion,
  },
  'commands': [
    for (final c in nimvelloCommands)
      {
        'name': c.name,
        'arguments': c.arguments,
        'usage': c.usage,
        'summary': c.summary,
        'json': c.json,
      },
  ],
  'packages': [
    for (final pkg in nimvelloPackageCatalog.values)
      {
        'name': pkg.name,
        'constraint': nimvelloPackageConstraint,
        'summary': pkg.summary,
        'autoWired': pkg.wiresPlugin,
        'docs': pkg.docs,
      },
  ],
  'docsTopics': [for (final t in nimvelloDocsTopics) t.toJson()],
  'templates': [for (final t in nimvelloTemplates) t.toJson()],
  'counts': {
    'components': catalog?.components.length,
    'docsTopics': nimvelloDocsTopics.length,
    'packages': nimvelloPackageCatalog.length,
    'commands': nimvelloCommands.length,
    'templates': nimvelloTemplates.length,
  },
  'outputTypes': nimvelloOutputTypes,
  'errorCodes': [
    for (final e in NimvelloErrorCode.all)
      {'code': e.code, 'meaning': e.meaning},
  ],
};

const nimvelloAgentsStartMarker = '<!-- nimvello:agents:start -->';
const nimvelloAgentsEndMarker = '<!-- nimvello:agents:end -->';

/// The managed block `nimvello make:agents` keeps in a project's `AGENTS.md`.
/// It points at the lookup commands instead of copying the catalog, so it
/// does not go stale when packages are upgraded.
String nimvelloAgentsSection() =>
    '''
$nimvelloAgentsStartMarker
## Nimvello

This app uses Nimvello. Look things up from the installed version instead of guessing:

- `dart run nimvello_cli search <query>` finds components, docs, packages, and commands. Search before writing a new widget.
- `dart run nimvello_cli component <Name>` prints constructor parameters, docs, and any installed keyboard, label, and theme override guidance. Read it before using an unfamiliar API; do not guess parameters or assume guidance exists for every export.
- `dart run nimvello_cli docs <topic>` prints a guide. Read `architecture` and `boundary` before moving code between layers.
- `dart run nimvello_cli doctor` checks wiring and the SDK baseline.
- Add `--json` to `search`, `component`, `docs`, or `manifest` for a versioned envelope. Branch on the error `code`, not the message.

Rules:

- Domain models, routes, endpoints, permissions, copy, and brand stay in the app.
- `nimvello_flutter_ui` components are controlled: the caller owns values and callbacks.
- UI permission checks are not backend authorization.
- No secrets in this file or in `.ai/`.
- After a change run `dart format .`, `flutter analyze`, and the tests for what you touched.
$nimvelloAgentsEndMarker
''';

/// Returns [existing] with the managed block inserted or replaced. Text
/// outside the markers is kept byte for byte.
String upsertNimvelloAgentsSection(String existing) {
  final section = nimvelloAgentsSection().trimRight();
  final start = existing.indexOf(nimvelloAgentsStartMarker);
  final end = existing.indexOf(nimvelloAgentsEndMarker);
  if (start >= 0 && end > start) {
    return existing.replaceRange(
      start,
      end + nimvelloAgentsEndMarker.length,
      section,
    );
  }
  if (existing.trim().isEmpty) return '# AGENTS.md\n\n$section\n';
  final separator = existing.endsWith('\n') ? '\n' : '\n\n';
  return '$existing$separator$section\n';
}

/// Whether [content] holds a managed block that differs from the one this
/// CLI version writes. `false` when there is no block at all.
bool nimvelloAgentsSectionIsStale(String content) {
  final start = content.indexOf(nimvelloAgentsStartMarker);
  final end = content.indexOf(nimvelloAgentsEndMarker);
  if (start < 0 || end < start) return false;
  return content.substring(start, end + nimvelloAgentsEndMarker.length) !=
      nimvelloAgentsSection().trimRight();
}
