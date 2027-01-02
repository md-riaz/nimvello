// Verifies that documentation matches shipped code, and regenerates the
// doc blocks that are derived from registries.
//
//   tool/check_docs.sh            check only; exits 1 on any drift
//   tool/check_docs.sh --write    rewrite generated blocks, then check
//
// Sources of truth:
//   CLI commands          nimvelloCommands        (lib/nimvello_cli.dart)
//   Installable packages  nimvelloPackageCatalog  (lib/nimvello_cli.dart)
//   UI components         packages/nimvello_flutter_ui/components.json
//   SDK baseline          nimvelloMin*Version     (lib/nimvello_cli.dart)
//   Core inventory        packages/nimvello/lib   (imports and exports)
//   Package graph         packages/*/pubspec.yaml
import 'dart:convert';
import 'dart:io';

import 'package:nimvello_cli/nimvello_cli.dart';
import 'package:path/path.dart' as p;

late final String _root;
final _problems = <String>[];

void _fail(String message) => _problems.add(message);

String _read(String relative) => utf8
    .decode(
      File(p.join(_root, relative)).readAsBytesSync(),
      allowMalformed: true,
    )
    .replaceAll('\r\n', '\n');

bool _exists(String relative) =>
    FileSystemEntity.typeSync(p.join(_root, relative)) !=
    FileSystemEntityType.notFound;

void main(List<String> args) {
  final write = args.contains('--write');
  final top = Process.runSync('git', ['rev-parse', '--show-toplevel']);
  if (top.exitCode != 0) {
    stderr.writeln('check_docs must run inside the git repository.');
    exit(2);
  }
  _root = top.stdout.toString().trim();

  final ui = _UiRegistry.load();
  final markdown = _trackedMarkdown();

  _checkGeneratedBlocks(ui, write: write);
  _checkUiRegistry(ui);
  _checkCommands(markdown);
  _checkPackages();
  _checkDocsTopics();
  _checkStaleClaims(ui);
  _checkPermissionExports();
  _checkLinksAndPaths(markdown);
  _checkBaselineAndHistory();
  _checkPackageGraph();

  if (_problems.isEmpty) {
    stdout.writeln(
      '✓ Docs match code '
      '(${markdown.length} Markdown files, ${nimvelloCommands.length} commands, '
      '${nimvelloPackageCatalog.length} packages, ${ui.names.length} UI exports).',
    );
    return;
  }
  for (final problem in _problems) {
    stderr.writeln('✗ $problem');
  }
  stderr.writeln('${_problems.length} documentation problem(s).');
  exit(1);
}

// ---------------------------------------------------------------------------
// Inputs
// ---------------------------------------------------------------------------

/// Tracked Markdown, minus vendored code, agent skills, and the two frozen
/// planning documents (historical by design; see [_checkBaselineAndHistory]).
List<String> _trackedMarkdown() {
  final result = Process.runSync('git', [
    'ls-files',
    '*.md',
  ], workingDirectory: _root);
  const skipPrefixes = ['third_party/', '.claude/', 'docs/planning/'];
  const skipFiles = {'nimvello.md', 'nimvello.part2.md'};
  return LineSplitter.split(result.stdout.toString())
      .where((f) => f.isNotEmpty && _exists(f))
      .where((f) => !skipPrefixes.any(f.startsWith))
      .where((f) => !skipFiles.contains(f))
      .toList();
}

class _UiLayer {
  _UiLayer(this.number, this.title, this.components);
  final int number;
  final String title;
  final List<({String name, String file})> components;
}

class _UiRegistry {
  _UiRegistry(this.layers);
  final List<_UiLayer> layers;

  static const path = 'packages/nimvello_flutter_ui/components.json';

  static _UiRegistry load() {
    final json = jsonDecode(_read(path)) as Map<String, dynamic>;
    return _UiRegistry([
      for (final layer in json['layers'] as List)
        _UiLayer(layer['layer'] as int, layer['title'] as String, [
          for (final c in layer['components'] as List)
            (name: c['name'] as String, file: c['file'] as String),
        ]),
    ]);
  }

  Iterable<String> get names =>
      layers.expand((l) => l.components.map((c) => c.name));
  Set<String> get files =>
      layers.expand((l) => l.components.map((c) => c.file)).toSet();
  int get maxLayer =>
      layers.map((l) => l.number).reduce((a, b) => a > b ? a : b);
}

// ---------------------------------------------------------------------------
// Generated blocks
// ---------------------------------------------------------------------------

String _commandsTable() {
  final rows = [
    '| Command | What it does |',
    '|---|---|',
    for (final c in nimvelloCommands)
      '| `${c.usage.replaceAll('|', r'\|')}` | ${c.summary} |',
  ];
  return rows.join('\n');
}

String _packagesTable({required String fromDir}) {
  final rows = [
    '| Package | What it is | Wiring | Docs |',
    '|---|---|---|---|',
    for (final pkg in nimvelloPackageCatalog.values)
      '| `${pkg.name}` | ${pkg.summary} | ${pkg.wiring} | '
          '[${p.basenameWithoutExtension(pkg.docs)}]'
          '(${p.posix.relative(pkg.docs, from: fromDir)}) |',
  ];
  return rows.join('\n');
}

String _docsTopicsTable() {
  final rows = [
    '| Topic | Page |',
    '|---|---|',
    for (final t in nimvelloDocsTopics)
      '| `${t.id}` | [${t.title}]'
          '(${p.posix.relative(t.path, from: 'docs')}) |',
  ];
  return rows.join('\n');
}

String _errorCodesTable() {
  final rows = [
    '| Code | Reported when |',
    '|---|---|',
    for (final e in NimvelloErrorCode.all) '| `${e.code}` | ${e.meaning} |',
  ];
  return rows.join('\n');
}

/// Every `nimvello docs` topic must point at a page that exists.
void _checkDocsTopics() {
  for (final topic in nimvelloDocsTopics) {
    if (!_exists(topic.path)) {
      _fail(
        'nimvelloDocsTopics: `${topic.id}` points at missing ${topic.path}.',
      );
    }
  }
}

String _uiLayersTable(_UiRegistry ui) {
  final rows = [
    '| Layer | Focus | Exports |',
    '|---|---|---|',
    for (final layer in ui.layers)
      '| ${layer.number} | ${layer.title} | '
          '${layer.components.map((c) => '`${c.name}`').join(', ')} |',
  ];
  return rows.join('\n');
}

void _checkGeneratedBlocks(_UiRegistry ui, {required bool write}) {
  final blocks = <(String file, String id, String source, String body)>[
    (
      'docs/commands.md',
      'cli-commands',
      'packages/nimvello_cli/lib/nimvello_cli.dart',
      _commandsTable(),
    ),
    (
      'docs/commands.md',
      'installable-packages',
      'packages/nimvello_cli/lib/nimvello_cli.dart',
      _packagesTable(fromDir: 'docs'),
    ),
    (
      'README.md',
      'installable-packages',
      'packages/nimvello_cli/lib/nimvello_cli.dart',
      _packagesTable(fromDir: '.'),
    ),
    ('docs/packages/ui.md', 'ui-layers', _UiRegistry.path, _uiLayersTable(ui)),
    (
      _adr,
      'core-inventory',
      'packages/nimvello/lib',
      _CoreInventory.scan().toMarkdown(),
    ),
    (_adr, 'package-graph', 'packages/*/pubspec.yaml', _packageGraphTable()),
    (
      'docs/agent-tooling.md',
      'docs-topics',
      'packages/nimvello_cli/lib/src/discovery.dart',
      _docsTopicsTable(),
    ),
    (
      'docs/agent-tooling.md',
      'error-codes',
      'packages/nimvello_cli/lib/src/discovery.dart',
      _errorCodesTable(),
    ),
    (
      'docs/agent-tooling.md',
      'agents-section',
      'packages/nimvello_cli/lib/src/discovery.dart',
      '````markdown\n${nimvelloAgentsSection().trimRight()}\n````',
    ),
  ];

  for (final (file, id, source, body) in blocks) {
    final open =
        '<!-- generated:$id source=$source — do not edit; '
        'run tool/check_docs.sh --write -->';
    final close = '<!-- /generated:$id -->';
    final content = _read(file);
    final pattern = RegExp(
      '<!-- generated:${RegExp.escape(id)} [^\n]*-->\n.*?\n'
      '${RegExp.escape(close)}',
      dotAll: true,
    );
    final match = pattern.firstMatch(content);
    if (match == null) {
      _fail('$file: missing generated block "$id" ($open … $close).');
      continue;
    }
    final expected = '$open\n$body\n$close';
    if (match.group(0) == expected) continue;
    if (write) {
      File(p.join(_root, file)).writeAsStringSync(
        content.replaceRange(match.start, match.end, expected),
      );
      stdout.writeln('Regenerated $file ($id).');
    } else {
      _fail(
        '$file: generated block "$id" is stale — '
        'run tool/check_docs.sh --write and commit.',
      );
    }
  }
}

// ---------------------------------------------------------------------------
// nimvello_flutter_ui: exports ↔ registry ↔ docs
// ---------------------------------------------------------------------------

void _checkUiRegistry(_UiRegistry ui) {
  const lib = 'packages/nimvello_flutter_ui/lib';
  final exports = RegExp(r"^export '(?!package:)([^']+)';", multiLine: true)
      .allMatches(_read('$lib/nimvello_flutter_ui.dart'))
      .map((m) => m.group(1)!)
      .toSet();

  for (final file in exports.difference(ui.files)) {
    _fail('${_UiRegistry.path}: exported file $file has no registry entry.');
  }
  for (final file in ui.files.difference(exports)) {
    _fail(
      '${_UiRegistry.path}: $file is not exported by nimvello_flutter_ui.dart.',
    );
  }

  // Every public top-level declaration in an exported file must be listed.
  final declaration = RegExp(
    r'^(?:(?:abstract|final|sealed|base|interface) )*'
    r'(?:class|enum|extension|mixin|typedef) (\w+)'
    r'|^[A-Z][\w<>?, ]* (\w+)\(',
    multiLine: true,
  );
  final registered = ui.names.toSet();
  final docs = _read('docs/packages/ui.md');
  for (final file in exports.intersection(ui.files)) {
    final declared = declaration
        .allMatches(_read('$lib/$file'))
        .map((m) => m.group(1) ?? m.group(2)!)
        .where((name) => !name.startsWith('_'))
        .toSet();
    for (final name in declared.difference(registered)) {
      _fail('${_UiRegistry.path}: public `$name` ($file) is not registered.');
    }
    for (final layer in ui.layers) {
      for (final c in layer.components.where((c) => c.file == file)) {
        if (!declared.contains(c.name)) {
          _fail('${_UiRegistry.path}: `${c.name}` is not declared in $file.');
        }
      }
    }
  }
  for (final name in registered) {
    if (!RegExp('\\b${RegExp.escape(name)}\\b').hasMatch(docs)) {
      _fail('docs/packages/ui.md: does not mention `$name`.');
    }
  }
}

// ---------------------------------------------------------------------------
// CLI: registry ↔ parser ↔ every mention in docs and generated templates
// ---------------------------------------------------------------------------

void _checkCommands(List<String> markdown) {
  const bin = 'packages/nimvello_cli/bin/nimvello_cli.dart';
  final source = _read(bin);
  final registered = nimvelloCommands.map((c) => c.name).toSet();

  final switchBody = source.substring(
    source.indexOf('switch (arguments.first)'),
    source.indexOf('default:'),
  );
  final parsed = RegExp(r"case '([^']+)':")
      .allMatches(switchBody)
      .map((m) => m.group(1)!)
      .toSet();
  for (final name in parsed.difference(registered)) {
    _fail('$bin: command `$name` is parsed but not in nimvelloCommands.');
  }
  for (final name in registered.difference(parsed)) {
    _fail('$bin: nimvelloCommands lists `$name` but main() does not parse it.');
  }

  // Any `nimvello <word>` / `nimvello_cli <word>` that looks like a command
  // (new, doctor, help, or anything with make/install) must be registered.
  // The CLI sources are included because they hold the generated-app templates,
  // including the `.ai/` context files.
  final mention = RegExp(
    r'\bnimvello(?:_cli)? ((?:make|install)(?::[a-z_]+)?|new|doctor)\b',
  );
  for (final file in [
    ...markdown,
    bin,
    'packages/nimvello_cli/lib/nimvello_cli.dart',
    ..._dartFiles('packages/nimvello_cli/lib/src'),
  ]) {
    for (final match in mention.allMatches(_read(file))) {
      if (!registered.contains(match.group(1))) {
        _fail('$file: mentions unknown command `nimvello ${match.group(1)}`.');
      }
    }
  }
}

// ---------------------------------------------------------------------------
// Installable packages
// ---------------------------------------------------------------------------

void _checkPackages() {
  final nav = _read('mkdocs.yml');
  for (final pkg in nimvelloPackageCatalog.values) {
    if (!_exists('packages/${pkg.name}/pubspec.yaml')) {
      _fail('nimvelloPackageCatalog: packages/${pkg.name} does not exist.');
    }
    if (!_exists(pkg.docs)) {
      _fail(
        'nimvelloPackageCatalog: ${pkg.name} docs page ${pkg.docs} missing.',
      );
    } else if (!nav.contains(p.posix.relative(pkg.docs, from: 'docs'))) {
      _fail('mkdocs.yml: nav does not include ${pkg.docs}.');
    }
    if (!_exists('packages/${pkg.name}/README.md')) {
      _fail('packages/${pkg.name}: missing README.md.');
    }
  }
  for (final match in RegExp(
    r':\s*([\w/-]+\.md)\s*$',
    multiLine: true,
  ).allMatches(nav)) {
    if (!_exists('docs/${match.group(1)}')) {
      _fail('mkdocs.yml: nav entry docs/${match.group(1)} does not exist.');
    }
  }
}

// ---------------------------------------------------------------------------
// Claims that contradict shipped state
// ---------------------------------------------------------------------------

void _checkStaleClaims(_UiRegistry ui) {
  const files = [
    'docs/packages/ui.md',
    'docs/roadmap.md',
    'examples/nimvello_ui_gallery/README.md',
    'packages/nimvello_flutter_ui/README.md',
    'packages/nimvello_flutter_ui/pubspec.yaml',
    'packages/nimvello_cli/lib/nimvello_cli.dart',
  ];
  final stale = RegExp(
    r'up next|future layer|not shipped yet|layer 1 only|layers? \d-\d\b'
    '|components come in a later layer',
    caseSensitive: false,
  );
  final layerRef = RegExp(r'\bLayers? (\d+)');
  for (final file in files) {
    if (!_exists(file)) continue;
    final content = _read(file);
    for (final match in stale.allMatches(content)) {
      _fail(
        '$file: "${match.group(0)}" reads as a stale roadmap claim; '
        'describe what ships (${ui.maxLayer} layers).',
      );
    }
    for (final match in layerRef.allMatches(content)) {
      if (int.parse(match.group(1)!) > ui.maxLayer) {
        _fail('$file: refers to ${match.group(0)}, which is not registered.');
      }
    }
  }
  // The gallery must show every component layer it claims to showcase.
  final gallery = _read('examples/nimvello_ui_gallery/README.md');
  for (final layer in ui.layers.where((l) => l.number > 1)) {
    if (!gallery.contains('Layer ${layer.number}')) {
      _fail(
        'examples/nimvello_ui_gallery/README.md: '
        'does not describe Layer ${layer.number} (${layer.title}).',
      );
    }
  }
}

// The permissions row lists classes exported from the permissions library.
void _checkPermissionExports() {
  const docs = 'docs/framework-app-boundary.md';
  const lib = 'packages/nimvello/lib';
  const service = 'src/permissions/permission_service.dart';
  final row = RegExp(
    r'^\| \*\*Permissions\*\* \| ([^|]+) \|',
    multiLine: true,
  ).firstMatch(_read(docs))?.group(1);
  if (row == null) {
    _fail('$docs: missing Permissions row.');
    return;
  }
  final exported = _read('$lib/nimvello.dart').contains("export '$service';");
  // The contracts are in nimvello_core, which the umbrella re-exports.
  final declarations = exported
      ? _read('$lib/$service') +
            _read('packages/nimvello_core/lib/src/contracts.dart')
      : '';
  for (final match in RegExp(r'`([^`]+)`').allMatches(row)) {
    final name = match.group(1)!;
    final declaration = RegExp(
      '^(?:(?:abstract|base|interface|final|sealed) )*class '
      '${RegExp.escape(name)}\\b',
      multiLine: true,
    );
    if (!declaration.hasMatch(declarations)) {
      _fail('$docs: `$name` is not an exported permission class.');
    }
  }
}

// ---------------------------------------------------------------------------
// Links and documented paths
// ---------------------------------------------------------------------------

String _slug(String heading) {
  var text = heading
      .replaceAll(RegExp(r'`'), '')
      .replaceAllMapped(RegExp(r'\[([^\]]*)\]\([^)]*\)'), (m) => m.group(1)!)
      .toLowerCase()
      .trim();
  text = text.replaceAll(RegExp(r'[^\p{L}\p{N}\s_-]', unicode: true), '');
  return text.replaceAll(RegExp(r'\s'), '-');
}

Set<String> _anchors(String content) {
  final withoutCode = content.replaceAll(
    RegExp(r'^```.*?^```', multiLine: true, dotAll: true),
    '',
  );
  final seen = <String, int>{};
  final anchors = <String>{};
  for (final match in RegExp(
    r'^#{1,6}\s+(.+?)\s*#*$',
    multiLine: true,
  ).allMatches(withoutCode)) {
    final slug = _slug(match.group(1)!);
    final count = seen.update(slug, (n) => n + 1, ifAbsent: () => 0);
    anchors.add(count == 0 ? slug : '$slug-$count');
    // mkdocs collapses repeated hyphens; GitHub keeps them. Accept both.
    anchors.add(slug.replaceAll(RegExp(r'-{2,}'), '-'));
  }
  return anchors;
}

void _checkLinksAndPaths(List<String> markdown) {
  final link = RegExp(r'(?<!\!)\[[^\]]*\]\(([^)\s]+)(?:\s+"[^"]*")?\)');
  final path = RegExp(
    r'`((?:packages|examples|docs|tool|\.github)/[\w./-]*[\w/])`',
  );
  final fence = RegExp(r'^```.*?^```', multiLine: true, dotAll: true);

  for (final file in markdown) {
    final content = _read(file).replaceAll(fence, '');
    final dir = p.posix.dirname(file);

    for (final match in link.allMatches(content)) {
      final target = match.group(1)!;
      if (RegExp(r'^[a-z][a-z0-9+.-]*:').hasMatch(target)) continue;
      // Directory-style links (../api/, ../demo/) point at pages the docs
      // site build produces, not at files in this repository.
      if (target.endsWith('/')) continue;
      final hash = target.indexOf('#');
      final rawPath = hash == -1 ? target : target.substring(0, hash);
      final anchor = hash == -1 ? '' : target.substring(hash + 1);
      final resolved = rawPath.isEmpty
          ? file
          : p.posix.normalize(p.posix.join(dir, rawPath));
      if (!_exists(resolved)) {
        _fail('$file: broken link $target');
        continue;
      }
      if (anchor.isNotEmpty && resolved.endsWith('.md')) {
        if (!_anchors(_read(resolved)).contains(anchor.toLowerCase())) {
          _fail('$file: link $target points at a missing heading.');
        }
      }
    }

    for (final match in path.allMatches(content)) {
      final documented = match.group(1)!;
      if (documented.contains('*') || documented.contains('<')) continue;
      // `docs/…` directories can also be a generated app's own (for
      // example `docs/reminders/`), so only files are checked there.
      if (documented.startsWith('docs/') && p.extension(documented).isEmpty) {
        continue;
      }
      if (!_exists(documented)) {
        _fail('$file: documented path `$documented` does not exist.');
      }
    }
  }
}

// ---------------------------------------------------------------------------
// SDK baseline and historical planning documents
// ---------------------------------------------------------------------------

void _checkBaselineAndHistory() {
  final toolchain = _read('docs/toolchain.md');
  for (final (tool, version) in [
    ('Flutter', nimvelloMinFlutterVersion),
    ('Dart', nimvelloMinDartVersion),
  ]) {
    if (!toolchain.contains('| $tool | $version |')) {
      _fail('docs/toolchain.md: baseline table must list $tool $version.');
    }
  }
  final baseline = _read('tool/check_baseline.sh');
  if (!baseline.contains('MIN_DART="$nimvelloMinDartVersion"') ||
      !baseline.contains('MIN_FLUTTER="$nimvelloMinFlutterVersion"')) {
    _fail(
      'tool/check_baseline.sh: minimums differ from nimvello_cli constants.',
    );
  }
  for (final file in ['nimvello.md', 'nimvello.part2.md']) {
    final head = LineSplitter.split(_read(file)).take(12).join('\n');
    if (!head.toLowerCase().contains('historical')) {
      _fail('$file: must open with a "historical planning document" banner.');
    }
  }
}

// ---------------------------------------------------------------------------
// Package graph and core inventory (docs/adr/0001-package-graph.md)
// ---------------------------------------------------------------------------

const _adr = 'docs/adr/0001-package-graph.md';

/// Pub packages that ship native code or need per-platform setup. Pulling
/// one in costs every app that depends on the owning package.
const _nativePackages = {
  'flutter_secure_storage',
  'shared_preferences',
  'file_picker',
  'image_picker',
};

List<String> _dartFiles(String dir) {
  final result = Process.runSync('git', [
    'ls-files',
    '$dir/*.dart',
  ], workingDirectory: _root);
  final files = LineSplitter.split(result.stdout.toString())
      .where((f) => f.isNotEmpty && _exists(f))
      .toSet();
  final directory = Directory(p.join(_root, dir));
  if (directory.existsSync()) {
    files.addAll(
      directory
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart'))
          .map(
            (f) => p.posix.join(
              dir,
              p.relative(f.path, from: directory.path).replaceAll('\\', '/'),
            ),
          ),
    );
  }
  return files.toList();
}

/// What `packages/nimvello` exports and how its capability folders depend on
/// each other and on pub packages.
class _CoreInventory {
  final exports = <String, int>{};
  final files = <String, int>{};
  final external = <String, Set<String>>{};
  final internal = <String, Set<String>>{};

  static _CoreInventory scan() {
    const lib = 'packages/nimvello/lib';
    final inventory = _CoreInventory();
    final directive = RegExp(r"^(?:import|export) '([^']+)'", multiLine: true);

    for (final match in directive.allMatches(_read('$lib/nimvello.dart'))) {
      final target = match.group(1)!;
      if (!target.startsWith('src/')) continue;
      final folder = target.split('/')[1];
      inventory.exports.update(folder, (n) => n + 1, ifAbsent: () => 1);
    }

    for (final file in _dartFiles('$lib/src')) {
      final parts = p.posix.relative(file, from: '$lib/src').split('/');
      final folder = parts.first;
      inventory.files.update(folder, (n) => n + 1, ifAbsent: () => 1);
      inventory.external.putIfAbsent(folder, () => {});
      inventory.internal.putIfAbsent(folder, () => {});
      for (final match in directive.allMatches(_read(file))) {
        final target = match.group(1)!;
        if (target.startsWith('dart:')) continue;
        String? other;
        if (target.startsWith('package:nimvello/src/')) {
          other = target.split('/')[2];
        } else if (target.startsWith('package:')) {
          inventory.external[folder]!.add(target.substring(8).split('/').first);
        } else {
          final resolved = p.posix.normalize(
            p.posix.join(p.posix.dirname(file), target),
          );
          final relative = p.posix.relative(resolved, from: '$lib/src');
          if (!relative.startsWith('..')) other = relative.split('/').first;
        }
        if (other != null && other != folder) {
          inventory.internal[folder]!.add(other);
        }
      }
    }
    return inventory;
  }

  /// Folder pairs that import each other, each listed once.
  List<String> get cycles {
    final found = <String>{};
    for (final a in internal.keys) {
      for (final b in internal[a]!) {
        if (internal[b]?.contains(a) ?? false) {
          found.add(([a, b]..sort()).join(' ↔ '));
        }
      }
    }
    return found.toList()..sort();
  }

  String toMarkdown() {
    String list(Iterable<String> items) =>
        items.isEmpty ? '—' : (items.toList()..sort()).join(', ');
    final rows = [
      '| Folder | Files | Exported files | Pub packages | '
          'Imports from other folders |',
      '|---|---|---|---|---|',
      for (final folder in files.keys.toList()..sort())
        '| `$folder` | ${files[folder]} | ${exports[folder] ?? 0} | '
            '${list(external[folder]!.map((e) => _nativePackages.contains(e) ? '**$e**' : e))} | '
            '${list(internal[folder]!)} |',
      '',
      'Bold pub packages ship native code. '
          'Folder pairs that import each other (${cycles.length}): '
          '${cycles.isEmpty ? 'none' : cycles.join('; ')}.',
    ];
    return rows.join('\n');
  }
}

/// Local package name → the local packages and pub packages it depends on.
Map<String, ({List<String> local, List<String> pub})> _packageGraph() {
  final pubspecs = Process.runSync('git', [
    'ls-files',
    'packages/*/pubspec.yaml',
  ], workingDirectory: _root);
  final names = <String, String>{};
  for (final file in LineSplitter.split(pubspecs.stdout.toString())) {
    if (file.isEmpty) continue;
    names[p.posix.basename(p.posix.dirname(file))] = file;
  }
  final graph = <String, ({List<String> local, List<String> pub})>{};
  for (final entry in names.entries) {
    final content = _read(entry.value);
    final block = RegExp(
      r'^dependencies:\n((?:(?:  .*|\s*)\n)*)',
      multiLine: true,
    ).firstMatch(content)?.group(1);
    final deps = RegExp(r'^  ([a-z_0-9]+):', multiLine: true)
        .allMatches(block ?? '')
        .map((m) => m.group(1)!)
        .where((d) => d != 'flutter')
        .toList();
    graph[entry.key] = (
      local: deps.where(names.containsKey).toList()..sort(),
      pub: deps.where((d) => !names.containsKey(d)).toList()..sort(),
    );
  }
  return graph;
}

String _packageGraphTable() {
  final graph = _packageGraph();
  String list(List<String> items) =>
      items.isEmpty ? '—' : items.map((i) => '`$i`').join(', ');
  return [
    '| Package | Depends on (local) | Depends on (pub) |',
    '|---|---|---|',
    for (final name in graph.keys.toList()..sort())
      '| `$name` | ${list(graph[name]!.local)} | ${list(graph[name]!.pub)} |',
  ].join('\n');
}

/// Rules that already hold and must keep holding while packages are split.
void _checkPackageGraph() {
  final graph = _packageGraph();

  // 1. Local package dependencies are acyclic.
  final state = <String, int>{};
  bool hasCycle(String node, List<String> trail) {
    if (state[node] == 2) return false;
    if (state[node] == 1) {
      _fail('Package dependency cycle: ${[...trail, node].join(' → ')}.');
      return true;
    }
    state[node] = 1;
    for (final next in graph[node]?.local ?? const <String>[]) {
      if (hasCycle(next, [...trail, node])) return true;
    }
    state[node] = 2;
    return false;
  }

  for (final name in graph.keys) {
    if (hasCycle(name, const [])) break;
  }

  // 2. nimvello_flutter_ui may depend on Flutter and its Material UI entrypoint only.
  final ui = graph['nimvello_flutter_ui'];
  if (ui != null &&
      (ui.local.isNotEmpty || ui.pub.any((name) => name != 'material_ui'))) {
    _fail(
      'nimvello_flutter_ui may depend only on flutter and material_ui, found: '
      '${[...ui.local, ...ui.pub].join(', ')}.',
    );
  }
  for (final file in _dartFiles('packages/nimvello_flutter_ui/lib')) {
    if (RegExp(r"import 'package:(nimvello|get)/").hasMatch(_read(file))) {
      _fail('$file: nimvello_flutter_ui must not import nimvello or get.');
    }
  }

  // 3. No capability package below the `nimvello` umbrella may depend back on
  //    `nimvello`, so the umbrella can safely compose and re-export them.
  for (final entry in graph.entries) {
    if (entry.key == 'nimvello') continue;
    if (entry.value.local.contains('nimvello')) {
      _fail('${entry.key} must not depend on the `nimvello` umbrella package.');
    }
  }
  final umbrella = graph['nimvello'];

  // 4. Every declared pub dependency of nimvello is actually imported.
  if (umbrella != null) {
    final imported = <String>{
      for (final file in _dartFiles('packages/nimvello/lib'))
        ...RegExp(
          r"^(?:import|export) 'package:([a-z_0-9]+)/",
          multiLine: true,
        ).allMatches(_read(file)).map((m) => m.group(1)!),
    };
    for (final dep in umbrella.pub.where((d) => !imported.contains(d))) {
      _fail('packages/nimvello/pubspec.yaml: `$dep` is declared but unused.');
    }
  }
}
