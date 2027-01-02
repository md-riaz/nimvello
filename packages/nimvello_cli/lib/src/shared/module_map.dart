import 'dart:convert';

import 'package:path/path.dart' as p;

import 'project_plan.dart';

/// Records a module in the generated `.ai/module-map.json`, if there is one.
void addToModuleMap(ProjectPlan plan, String name, String route) {
  final path = p.join('.ai', 'module-map.json');
  if (!plan.exists(path)) return;
  final map = jsonDecode(plan.read(path)) as Map<String, dynamic>;
  final modules = map['modules'] as List<dynamic>;
  if (modules.any((entry) => entry is Map && entry['name'] == name)) return;
  modules.add({'name': name, 'route': route});
  plan.write(path, '${const JsonEncoder.withIndent('  ').convert(map)}\n');
}
