import 'package:material_ui/material_ui.dart';
import 'package:nimvello/nimvello.dart';

/// Ends the session and returns to the login page. Put it in any app bar.
class LogoutButton extends StatelessWidget {
  const LogoutButton({super.key});

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: 'auth.log_out'.trans(),
    icon: const Icon(Icons.logout),
    onPressed: Nimvello.logout,
  );
}
