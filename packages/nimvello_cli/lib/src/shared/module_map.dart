import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

/// Records a module in the generated `.ai/module-map.json`, if there is one.
void addToModuleMap(String name, String route) {
  final file = File(p.join('.ai', 'module-map.json'));
  if (!file.existsSync()) return;
  final map = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
  final modules = map['modules'] as List<dynamic>;
  if (modules.any((entry) => entry is Map && entry['name'] == name)) return;
  modules.add({'name': name, 'route': route});
  file.writeAsStringSync(
    '${const JsonEncoder.withIndent('  ').convert(map)}\n',
  );
}
