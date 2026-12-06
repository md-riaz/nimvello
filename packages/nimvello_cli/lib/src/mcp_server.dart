import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../nimvello_cli.dart';

/// Local read-only MCP stdio server wrapping Nimvello's canonical CLI registries.
class NimvelloMcpServer {
  NimvelloMcpServer({String? projectDirectory})
    : projectDirectory = projectDirectory ?? Directory.current.path;

  final String projectDirectory;

  static const protocolVersion = '2024-11-05';

  static final List<Map<String, Object?>> toolDefinitions = [
    {
      'name': 'search',
      'description': 'Search Nimvello components, templates, docs topics, packages, and commands.',
      'annotations': {'readOnlyHint': true, 'destructiveHint': false},
      'inputSchema': {
        'type': 'object',
        'properties': {
          'query': {'type': 'string', 'description': 'Search query.'},
          'type': {
            'type': 'string',
            'enum': nimvelloSearchTypes,
            'description': 'Optional entry type filter.',
          },
          'limit': {
            'type': 'integer',
            'minimum': 1,
            'maximum': 50,
            'description': 'Maximum results to return (default 10).',
          },
        },
        'required': ['query'],
      },
    },
    {
      'name': 'component_get',
      'description': 'Inspect a nimvello_flutter_ui export from the project-installed version, or list all components.',
      'annotations': {'readOnlyHint': true, 'destructiveHint': false},
      'inputSchema': {
        'type': 'object',
        'properties': {
          'name': {
            'type': 'string',
            'description': 'Component name; omit to list all components.',
          },
          'detail': {
            'type': 'string',
            'enum': ['brief', 'full'],
            'description': 'Detail level (default brief).',
          },
          'source': {
            'type': 'boolean',
            'description': 'Include the installed source file path.',
          },
        },
      },
    },
    {
      'name': 'template_get',
      'description': 'Inspect a Nimvello page template specification, or list all templates.',
      'annotations': {'readOnlyHint': true, 'destructiveHint': false},
      'inputSchema': {
        'type': 'object',
        'properties': {
          'id': {
            'type': 'string',
            'description': 'Template ID; omit to list all templates.',
          },
        },
      },
    },
    {
      'name': 'docs_get',
      'description': 'Read a Nimvello documentation topic from the project-installed checkout, or list topics.',
      'annotations': {'readOnlyHint': true, 'destructiveHint': false},
      'inputSchema': {
        'type': 'object',
        'properties': {
          'topic': {
            'type': 'string',
            'description': 'Topic ID; omit to list available topics.',
          },
        },
      },
    },
    {
      'name': 'package_get',
      'description': 'Inspect an official installable Nimvello package, or list all catalog packages.',
      'annotations': {'readOnlyHint': true, 'destructiveHint': false},
      'inputSchema': {
        'type': 'object',
        'properties': {
          'name': {
            'type': 'string',
            'description': 'Package name; omit to list all packages.',
          },
        },
      },
    },
    {
      'name': 'doctor_summary',
      'description': 'Run read-only project diagnostics (nimvello dependency, Nimvello.boot() wiring, unwired plugins, and AGENTS.md freshness).',
      'annotations': {'readOnlyHint': true, 'destructiveHint': false},
      'inputSchema': {
        'type': 'object',
        'properties': {
          'projectPath': {
            'type': 'string',
            'description': 'Optional project directory override.',
          },
        },
      },
    },
  ];

  /// Serves newline-delimited JSON-RPC 2.0 MCP requests over [input] / [output].
  Future<void> serveStdio({
    Stream<List<int>>? input,
    StreamSink<List<int>>? output,
  }) async {
    final inStream = input ?? stdin;
    final outSink = output ?? stdout;
    final lines = inStream
        .transform(utf8.decoder)
        .transform(const LineSplitter());

    await for (final line in lines) {
      final trimmed = line.trim();
      if (trimmed.isEmpty) continue;
      Map<String, Object?>? response;
      try {
        final decoded = jsonDecode(trimmed);
        if (decoded is! Map<String, Object?>) {
          response = _jsonRpcError(null, -32600, 'Invalid Request');
        } else {
          response = await handleMessage(decoded);
        }
      } on FormatException catch (error) {
        response = _jsonRpcError(null, -32700, 'Parse error: ${error.message}');
      }
      if (response != null) {
        outSink.add(utf8.encode('${jsonEncode(response)}\n'));
      }
    }
  }

  /// Handles one decoded JSON-RPC 2.0 request. Returns `null` for notifications.
  Future<Map<String, Object?>?> handleMessage(
    Map<String, Object?> message,
  ) async {
    final id = message['id'];
    if (message['jsonrpc'] != '2.0') {
      return _jsonRpcError(id, -32600, 'Invalid JSON-RPC version.');
    }
    final method = message['method'];
    if (method is! String || method.isEmpty) {
      return _jsonRpcError(id, -32600, 'Missing method name.');
    }
    final rawParams = message['params'];
    if (rawParams != null && rawParams is! Map) {
      return _jsonRpcError(id, -32602, 'Params must be an object.');
    }

    // Notifications (no id) do not receive a JSON-RPC response.
    if (id == null) return null;

    final params = rawParams is Map
        ? Map<String, Object?>.from(rawParams)
        : const <String, Object?>{};

    switch (method) {
      case 'initialize':
        return _jsonRpcResult(id, {
          'protocolVersion': protocolVersion,
          'capabilities': {
            'tools': {'listChanged': false},
          },
          'serverInfo': {
            'name': nimvelloCliName,
            'version': nimvelloCliVersion,
          },
        });
      case 'ping':
        return _jsonRpcResult(id, <String, Object?>{});
      case 'tools/list':
        return _jsonRpcResult(id, {'tools': toolDefinitions});
      case 'tools/call':
        final name = params['name'];
        if (name is! String || name.isEmpty) {
          return _jsonRpcError(id, -32602, 'Tool name is required.');
        }
        final hasTool = toolDefinitions.any((t) => t['name'] == name);
        if (!hasTool) {
          return _jsonRpcError(id, -32602, 'Unknown tool: $name');
        }
        final rawArgs = params['arguments'];
        if (rawArgs != null && rawArgs is! Map) {
          return _jsonRpcError(
            id,
            -32602,
            'Tool arguments must be a JSON object.',
          );
        }
        final args = rawArgs is Map
            ? Map<String, Object?>.from(rawArgs)
            : const <String, Object?>{};
        return _jsonRpcResult(id, _callTool(name, args));
      default:
        return _jsonRpcError(id, -32601, 'Method not found: $method');
    }
  }

  Map<String, Object?> _callTool(String name, Map<String, Object?> args) {
    try {
      final payload = switch (name) {
        'search' => _search(args),
        'component_get' => _componentGet(args),
        'template_get' => _templateGet(args),
        'docs_get' => _docsGet(args),
        'package_get' => _packageGet(args),
        'doctor_summary' => _doctorSummary(args),
        _ => throw NimvelloCliError(
          NimvelloErrorCode.invalidArgument,
          'Unknown tool: $name',
        ),
      };
      return {
        'content': [
          {
            'type': 'text',
            'text': const JsonEncoder.withIndent('  ').convert(payload),
          },
        ],
        'structuredContent': payload,
        'isError': false,
      };
    } on NimvelloCliError catch (error) {
      final errPayload = nimvelloErrorEnvelope(error);
      return {
        'content': [
          {
            'type': 'text',
            'text': const JsonEncoder.withIndent('  ').convert(errPayload),
          },
        ],
        'structuredContent': errPayload,
        'isError': true,
      };
    } on FileSystemException catch (error) {
      final errPayload = nimvelloErrorEnvelope(
        NimvelloCliError(
          NimvelloErrorCode.invalidArgument,
          'File read failed: ${error.message}',
        ),
      );
      return {
        'content': [
          {
            'type': 'text',
            'text': const JsonEncoder.withIndent('  ').convert(errPayload),
          },
        ],
        'structuredContent': errPayload,
        'isError': true,
      };
    }
  }

  Map<String, Object?> _search(Map<String, Object?> args) {
    final query = args['query'];
    if (query is! String || query.trim().isEmpty) {
      throw const NimvelloCliError(
        NimvelloErrorCode.invalidArgument,
        'Argument "query" must be a non-empty string.',
      );
    }
    final type = args['type'];
    Set<String>? types;
    if (type != null) {
      if (type is! String || !nimvelloSearchTypes.contains(type)) {
        throw NimvelloCliError(
          NimvelloErrorCode.invalidArgument,
          'Invalid search type "$type". Expected one of: '
          '${nimvelloSearchTypes.join(', ')}.',
        );
      }
      types = {type};
    }
    final rawLimit = args['limit'];
    var limit = 10;
    if (rawLimit != null) {
      if (rawLimit is! int || rawLimit <= 0 || rawLimit > 50) {
        throw const NimvelloCliError(
          NimvelloErrorCode.invalidArgument,
          'Argument "limit" must be an integer between 1 and 50.',
        );
      }
      limit = rawLimit;
    }
    final project = NimvelloProject.find(projectDirectory);
    NimvelloUiCatalog? catalog;
    if (project != null &&
        project.packages.containsKey('nimvello_flutter_ui')) {
      catalog = NimvelloUiCatalog.load(project);
    }
    final hits = nimvelloSearch(
      query,
      catalog: catalog,
      types: types,
      limit: limit,
    );
    return nimvelloEnvelope('search.results', {
      'query': query,
      'results': [for (final h in hits) h.toJson()],
    }, project);
  }

  Map<String, Object?> _componentGet(Map<String, Object?> args) {
    final project = NimvelloProject.find(projectDirectory);
    final catalog = NimvelloUiCatalog.load(project);
    final name = args['name'];
    if (name == null || (name is String && name.trim().isEmpty)) {
      return nimvelloEnvelope('component.list', {
        'components': [for (final c in catalog.components) catalog.brief(c)],
      }, project);
    }
    if (name is! String) {
      throw const NimvelloCliError(
        NimvelloErrorCode.invalidArgument,
        'Argument "name" must be a string.',
      );
    }
    final detail = args['detail'] ?? 'brief';
    if (detail != 'brief' && detail != 'full') {
      throw const NimvelloCliError(
        NimvelloErrorCode.invalidArgument,
        'Argument "detail" must be "brief" or "full".',
      );
    }
    final includeSource = args['source'] == true;
    final component = catalog.find(name);
    final data = catalog.detail(component, full: detail == 'full');
    return nimvelloEnvelope('component.detail', {
      ...data,
      if (includeSource) 'sourcePath': catalog.sourcePath(component),
    }, project);
  }

  Map<String, Object?> _templateGet(Map<String, Object?> args) {
    final id = args['id'];
    if (id == null || (id is String && id.trim().isEmpty)) {
      return nimvelloEnvelope('template.list', {
        'templates': [for (final t in nimvelloTemplates) t.toJson()],
      }, null);
    }
    if (id is! String) {
      throw const NimvelloCliError(
        NimvelloErrorCode.invalidArgument,
        'Argument "id" must be a string.',
      );
    }
    final template = nimvelloTemplates.where((t) => t.id == id).firstOrNull;
    if (template == null) {
      throw NimvelloCliError(
        NimvelloErrorCode.unknownTemplate,
        'Unknown template: $id',
        suggestions: suggestNames(id, nimvelloTemplates.map((t) => t.id)),
      );
    }
    return nimvelloEnvelope('template.detail', template.toJson(), null);
  }

  Map<String, Object?> _docsGet(Map<String, Object?> args) {
    final project = NimvelloProject.find(projectDirectory);
    final id = args['topic'];
    if (id == null || (id is String && id.trim().isEmpty)) {
      return nimvelloEnvelope('docs.list', {
        'topics': [for (final t in nimvelloDocsTopics) t.toJson()],
      }, project);
    }
    if (id is! String) {
      throw const NimvelloCliError(
        NimvelloErrorCode.invalidArgument,
        'Argument "topic" must be a string.',
      );
    }
    final topic = nimvelloDocsTopics.where((t) => t.id == id).firstOrNull;
    if (topic == null) {
      throw NimvelloCliError(
        NimvelloErrorCode.unknownDocsTopic,
        'No docs topic named $id',
        suggestions: suggestNames(id, nimvelloDocsTopics.map((t) => t.id)),
      );
    }
    if (project == null) {
      throw const NimvelloCliError(
        NimvelloErrorCode.projectRequired,
        'Run inside a Flutter project so docs match installed Nimvello packages.',
      );
    }
    final file = project.docsFile(topic.path);
    final online = Uri.parse(nimvelloDocsSiteUrl)
        .resolve(
          '${topic.path.substring('docs/'.length, topic.path.length - 3)}/',
        )
        .toString();
    final content = file == null ? null : File(file).readAsStringSync();
    return nimvelloEnvelope('docs.page', {
      ...topic.toJson(),
      'installed': content != null,
      'file': file,
      'content': content,
      'online': online,
    }, project);
  }

  Map<String, Object?> _packageGet(Map<String, Object?> args) {
    final project = NimvelloProject.find(projectDirectory);
    final name = args['name'];
    if (name == null || (name is String && name.trim().isEmpty)) {
      return nimvelloEnvelope('package.list', {
        'packages': [
          for (final entry in nimvelloPackageCatalog.entries)
            {
              'name': entry.key,
              'summary': entry.value.summary,
              'pluginExpr': entry.value.pluginExpr,
              'wiresPlugin': entry.value.wiresPlugin,
              'wiring': entry.value.wiring,
              'docs': entry.value.docs,
              if (project != null)
                'installedVersion': project.packages[entry.key]?.version,
            },
        ],
      }, project);
    }
    if (name is! String) {
      throw const NimvelloCliError(
        NimvelloErrorCode.invalidArgument,
        'Argument "name" must be a string.',
      );
    }
    final pkg = nimvelloPackageCatalog[name];
    if (pkg == null) {
      throw NimvelloCliError(
        NimvelloErrorCode.invalidArgument,
        'Unknown Nimvello package: $name',
        suggestions: suggestNames(name, nimvelloPackageCatalog.keys),
      );
    }
    return nimvelloEnvelope('package.detail', {
      'name': pkg.name,
      'summary': pkg.summary,
      'importLine': pkg.importLine,
      'pluginExpr': pkg.pluginExpr,
      'wiresPlugin': pkg.wiresPlugin,
      'wiring': pkg.wiring,
      'docs': pkg.docs,
      'notes': pkg.notes,
      if (project != null)
        'installedVersion': project.packages[pkg.name]?.version,
    }, project);
  }

  Map<String, Object?> _doctorSummary(Map<String, Object?> args) {
    final override = args['projectPath'];
    final requestedDir = override is String && override.trim().isNotEmpty
        ? override
        : projectDirectory;
    final project = NimvelloProject.find(requestedDir);
    final targetDir = project?.root ?? requestedDir;
    final pubspecFile = File(p.join(targetDir, 'pubspec.yaml'));
    if (!pubspecFile.existsSync()) {
      throw NimvelloCliError(
        NimvelloErrorCode.projectRequired,
        'No pubspec.yaml found in $targetDir.',
      );
    }
    final pubspecContent = pubspecFile.readAsStringSync();
    final hasNimvello = pubspecDeclaresDependency(pubspecContent, 'nimvello');

    final mainFile = File(p.join(targetDir, 'lib', 'main.dart'));
    final mainContent = mainFile.existsSync()
        ? mainFile.readAsStringSync()
        : '';
    final callsBoot =
        mainContent.isNotEmpty && mainCallsNimvelloBoot(mainContent);

    final unwiredPlugins = <String>[];
    for (final pkg in nimvelloPackageCatalog.values) {
      if (!pkg.wiresPlugin) continue;
      if (!pubspecDeclaresDependency(pubspecContent, pkg.name)) continue;
      if (mainContent.isNotEmpty &&
          !bootWiresPlugin(mainContent, pkg.pluginExpr!)) {
        unwiredPlugins.add(pkg.name);
      }
    }

    final agentsFile = File(p.join(targetDir, 'AGENTS.md'));
    final agentsContent = agentsFile.existsSync()
        ? agentsFile.readAsStringSync()
        : '';
    final agentsStatus = agentsFile.existsSync()
        ? (nimvelloAgentsSectionIsStale(agentsContent) ? 'stale' : 'current')
        : 'missing';

    final warnings = <String>[
      if (!hasNimvello) 'pubspec.yaml does not declare nimvello.',
      if (!mainFile.existsSync()) 'lib/main.dart is missing.',
      if (mainFile.existsSync() && !callsBoot)
        'lib/main.dart does not call Nimvello.boot().',
      for (final pkg in unwiredPlugins)
        '$pkg is declared in pubspec.yaml but not wired into Nimvello.boot().',
      if (agentsStatus != 'current')
        'AGENTS.md managed Nimvello section is $agentsStatus.',
    ];

    return nimvelloEnvelope('doctor.summary', {
      'projectDirectory': targetDir,
      'healthy': hasNimvello && warnings.isEmpty,
      'hasNimvelloDependency': hasNimvello,
      'hasMainDart': mainFile.existsSync(),
      'callsNimvelloBoot': callsBoot,
      'unwiredPlugins': unwiredPlugins,
      'agentsMdStatus': agentsStatus,
      'warnings': warnings,
    }, project);
  }

  Map<String, Object?> _jsonRpcResult(Object id, Map<String, Object?> result) =>
      {'jsonrpc': '2.0', 'id': id, 'result': result};

  Map<String, Object?> _jsonRpcError(Object? id, int code, String message) => {
    'jsonrpc': '2.0',
    'id': id,
    'error': {'code': code, 'message': message},
  };
}
