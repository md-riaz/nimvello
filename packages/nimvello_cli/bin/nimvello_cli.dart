import 'dart:io';

import 'package:nimvello_cli/nimvello_cli.dart';
import 'package:nimvello_cli/src/commands/component.dart';
import 'package:nimvello_cli/src/commands/docs.dart';
import 'package:nimvello_cli/src/commands/doctor.dart';
import 'package:nimvello_cli/src/commands/help.dart';
import 'package:nimvello_cli/src/commands/install.dart';
import 'package:nimvello_cli/src/commands/install_push.dart';
import 'package:nimvello_cli/src/commands/make_agents.dart';
import 'package:nimvello_cli/src/commands/make_auth.dart';
import 'package:nimvello_cli/src/commands/make_lang.dart';
import 'package:nimvello_cli/src/commands/make_migration.dart';
import 'package:nimvello_cli/src/commands/make_module.dart';
import 'package:nimvello_cli/src/commands/make_notifications.dart';
import 'package:nimvello_cli/src/commands/make_pwa.dart';
import 'package:nimvello_cli/src/commands/make_repository.dart';
import 'package:nimvello_cli/src/commands/make_theme.dart';
import 'package:nimvello_cli/src/commands/manifest.dart';
import 'package:nimvello_cli/src/commands/mcp.dart';
import 'package:nimvello_cli/src/commands/new.dart';
import 'package:nimvello_cli/src/commands/search.dart';
import 'package:nimvello_cli/src/commands/template.dart';
import 'package:nimvello_cli/src/shared/args.dart';
import 'package:nimvello_cli/src/shared/failure.dart';
import 'package:nimvello_cli/src/shared/output.dart';

Future<void> main(List<String> arguments) async {
  if (arguments.isEmpty || ['help', '--help', '-h'].contains(arguments.first)) {
    runHelp();
    return;
  }

  if (arguments.skip(1).any((arg) => arg == '--help' || arg == '-h')) {
    final commands = nimvelloCommands.where((c) => c.name == arguments.first);
    if (commands.isNotEmpty) {
      final command = commands.first;
      stdout.writeln('${command.usage}\n${command.summary}');
      return;
    }
  }

  // `fail` sets `exitCode` and throws `CliExit` to abort the current command.
  // Catch it here so the process exits with that code instead of crashing with
  // an uncaught-exception stack trace.
  try {
    switch (arguments.first) {
      case 'list':
        runHelp();
      case 'make:migration':
        runMakeMigration(arguments.skip(1).toList());
      case 'make:repository':
        runMakeRepository(arguments.skip(1).toList());
      case 'new':
        await runNew(arguments.skip(1).toList());
      case 'make:module':
        runMakeModule(arguments.skip(1).toList());
      case 'make:auth':
        runMakeAuth(arguments.skip(1).toList());
      case 'make:theme':
        runMakeTheme(arguments.skip(1).toList());
      case 'make:lang':
        runMakeLang(arguments.skip(1).toList());
      case 'make:notifications':
        runMakeNotifications(arguments.skip(1).toList());
      case 'make:pwa':
        runMakePwa(arguments.skip(1).toList());
      case 'install:push':
        runInstallPush(arguments.skip(1).toList());
      case 'install':
        runInstall(arguments.skip(1).toList());
      case 'doctor':
        runDoctor();
      case 'make:agents':
        runMakeAgents(arguments.skip(1).toList());
      case 'search':
        runSearch(CliArgs(arguments.skip(1)));
      case 'template':
        runTemplate(CliArgs(arguments.skip(1)));
      case 'component':
        runComponent(CliArgs(arguments.skip(1)));
      case 'docs':
        runDocs(CliArgs(arguments.skip(1)));
      case 'manifest':
        runManifest(CliArgs(arguments.skip(1)));
      case 'mcp':
        await runMcp(CliArgs(arguments.skip(1)));
      default:
        throw NimvelloCliError(
          NimvelloErrorCode.unknownCommand,
          'Unknown command: ${arguments.first}',
          suggestions: suggestNames(
            arguments.first,
            nimvelloCommands.map((c) => c.name),
          ),
        );
    }
  } on NimvelloCliError catch (error) {
    reportError(error, json: arguments.contains('--json'));
  } on CliExit {
    // Message already printed by `fail`; `exitCode` is already set.
  } catch (error) {
    // Any other failure (e.g. a FileSystemException while scaffolding) should
    // surface as a clean message and non-zero exit, not a raw stack trace.
    stderr.writeln('An unexpected error occurred: $error');
    exitCode = 1;
  }
}
