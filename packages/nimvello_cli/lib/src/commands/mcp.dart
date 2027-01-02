import 'package:nimvello_cli/nimvello_cli.dart';

import '../shared/args.dart';

Future<void> runMcp(CliArgs args) async {
  args.parse(options: {'project'}, maxPositional: 0);
  await NimvelloMcpServer(projectDirectory: args.option('project'))
      .serveStdio();
}
