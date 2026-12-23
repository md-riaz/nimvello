import 'package:nimvello_db/nimvello_db.dart';

import 'migrations/create_expenses_migration.dart';

// nimvello:migration-imports

/// The app's database. `nimvello make:migration` and
/// `nimvello make:module --offline` add to it.
final appSchema = DbSchema.fromMigrations(
  location: DbLocation.applicationSupport,
  migrations: [
    CreateExpensesMigration(),
    // nimvello:migrations
  ],
  // Emptied when the user signs out.
  clearOnLogout: [
    'expenses',
    // nimvello:clear-on-logout
  ],
);
