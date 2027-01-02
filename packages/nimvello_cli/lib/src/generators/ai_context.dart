import 'notifications.dart';
import 'templates.g.dart';

/// The files of `.ai/`, by name.
Map<String, String> aiContextFiles(String title, bool withUsers) => {
  'project-context.md': aiProjectContextMd.render({'title': title}),
  'architecture.md': aiArchitectureMd.render(),
  'conventions.md': aiConventionsMd.render(),
  'api-contract.md': aiApiContractMd.render(),
  'module-map.json': aiModuleMapJson.render({
    'usersModule': withUsers
        ? ',\n    {"name": "users", "route": "/users"}'
        : '',
  }),
  'agent-rules.md': aiAgentRulesMd.render(),
  'tasks.md': aiTasksMd.render(),
  'notifications.md': notificationsAi,
};
