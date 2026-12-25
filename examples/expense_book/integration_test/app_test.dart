// The whole app on an Android emulator, against server/server.dart.
// See the README for how to run it.
import 'dart:convert';
import 'dart:io';

import 'package:expense_book/app/modules/expenses/pages/expenses_index_page.dart';
import 'package:expense_book/main.dart' as app;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nimvello/nimvello.dart';
import 'package:nimvello_offline/nimvello_offline.dart';

/// The computer, as the emulator sees it.
const _host = 'http://10.0.2.2';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('one day with the app', timeout: Timeout.none, (tester) async {
    await app.main();

    // Login. The server's 422 shows under the field.
    await tester.waitFor(find.text('Sign in'));
    await tester.signIn('wrong');
    await tester.waitFor(
      find.descendant(
        of: find.byType(TextFormField),
        matching: find.textContaining('do not match our records'),
      ),
    );
    await tester.signIn('password');
    await tester.waitFor(find.text('Total spent'));

    // Create, edit.
    await tester.tapOn(find.text('Expenses'));
    await tester.waitFor(find.text('No records found.'));
    await tester.addExpense('Tea', '30');
    await tester.waitUntil(() async => await _onServer() == 'Tea 30');
    await tester.tapOn(find.byTooltip('Edit'));
    await tester.fill('Amount', '35');
    await tester.tapOn(find.text('Save'));
    await tester.waitFor(_inList('35'));
    await tester.waitUntil(() async => await _onServer() == 'Tea 35');

    // Offline: the app goes on, and sends the changes by itself later.
    await _request('$_host:9000/offline?seconds=40', method: 'POST');
    await tester.waitUntil(() async => !NimvelloOffline.isOnline);
    await tester.addExpense('Bus', '50');
    // Not find.text: the form that is closing shows the same text.
    await tester.waitFor(_inList('Bus'));
    await tester.tapOn(find.byTooltip('Edit').first);
    await tester.fill('Amount', '40');
    await tester.tapOn(find.text('Save'));
    await tester.waitFor(_inList('40'));
    await tester.tapOn(find.text('Dashboard'));
    await tester.waitFor(find.text('2 changes wait for a connection'));
    await tester.waitUntil(() async => NimvelloOffline.isOnline);
    await tester.waitFor(find.text('Everything is saved on the server'));
    expect(await _onServer(), anyOf('Tea 40, Bus 50', 'Tea 35, Bus 40'));

    // Bangla, and back.
    await tester.tapOn(find.text('বাংলা'));
    await tester.waitFor(find.text('মোট খরচ'));
    await tester.tapOn(find.text('খরচ'));
    await tester.waitFor(find.text('পরিমাণ'));
    await tester.tapOn(find.text('ড্যাশবোর্ড'));
    await tester.tapOn(find.text('English'));
    await tester.waitFor(find.text('Total spent'));

    // The token stops working while a change waits: nothing is lost.
    await tester.tapOn(find.text('Expenses'));
    await tester.waitFor(find.text('Bus'));
    await _request('$_host:9000/offline?seconds=20', method: 'POST');
    await _api('/auth/logout-everywhere', method: 'POST');
    await tester.waitUntil(() async => !NimvelloOffline.isOnline);
    await tester.addExpense('Rice', '70');
    await tester.waitFor(find.text('Rice'));
    await tester.waitFor(find.textContaining('Your session has ended'));
    expect(await _onServer(), isNot(contains('Rice')));
    await tester.signIn('password');
    await tester.waitFor(find.text('Rice'));
    await tester.waitUntil(() async => (await _onServer()).contains('Rice 70'));

    // Delete everything.
    while (find.byTooltip('Delete').evaluate().isNotEmpty) {
      final left = find.byTooltip('Delete').evaluate().length - 1;
      await tester.tapOn(find.byTooltip('Delete').first);
      await tester.tapOn(find.widgetWithText(TextButton, 'Delete'));
      await tester.waitUntil(
        () async => find.byTooltip('Delete').evaluate().length == left,
      );
    }
    await tester.waitUntil(() async => await _onServer() == '');

    // Logout.
    await tester.tapOn(find.text('Dashboard'));
    await tester.tapOn(find.byTooltip('Log out'));
    await tester.waitFor(find.text('Password'));
    expect(Nimvello.auth.check, isFalse);
  });
}

Finder _inList(String text) => find.descendant(
  of: find.byType(ExpensesIndexPage),
  matching: find.text(text),
);

/// The expenses that the server has, as `Tea 30, Bus 50`.
Future<String> _onServer() async {
  final answer = await _api('/expenses') as Map<String, dynamic>;
  final rows = (answer['data'] as List).cast<Map<String, dynamic>>();
  return rows.map((row) => '${row['name']} ${row['amount']}').join(', ');
}

/// Calls the API beside the app, with a login of its own.
Future<Object?> _api(String path, {String method = 'GET'}) async {
  final login = await _request(
    '$_host:8000/api/auth/login',
    method: 'POST',
    body: {'email': 'ada@example.com', 'password': 'password'},
  ) as Map<String, dynamic>;
  return _request(
    '$_host:8000/api$path',
    method: method,
    token: login['token'] as String,
  );
}

Future<Object?> _request(
  String url, {
  required String method,
  Object? body,
  String? token,
}) async {
  final client = HttpClient();
  try {
    final request = await client.openUrl(method, Uri.parse(url));
    if (token != null) request.headers.set('Authorization', 'Bearer $token');
    if (body != null) request.write(jsonEncode(body));
    final text = await utf8.decodeStream(await request.close());
    return text.isEmpty ? null : jsonDecode(text);
  } finally {
    client.close();
  }
}

extension on WidgetTester {
  Future<void> waitUntil(Future<bool> Function() done) async {
    final deadline = DateTime.now().add(const Duration(minutes: 2));
    while (!await done()) {
      if (DateTime.now().isAfter(deadline)) fail('Waited for two minutes.');
      await pump(const Duration(milliseconds: 200));
    }
  }

  Future<void> waitFor(Finder finder) async {
    debugPrint('waiting for $finder');
    final deadline = DateTime.now().add(const Duration(minutes: 2));
    while (finder.evaluate().isEmpty) {
      if (DateTime.now().isAfter(deadline)) {
        final texts = find.byType(Text).evaluate().map((e) => e.widget);
        fail('Not on the screen: $finder. There are: $texts');
      }
      await pump(const Duration(milliseconds: 200));
    }
  }

  /// Taps once the page has stopped moving.
  Future<void> tapOn(Finder finder) async {
    await waitFor(finder);
    await pump(const Duration(milliseconds: 600));
    await tap(finder);
    await pump(const Duration(milliseconds: 600));
  }

  Future<void> fill(String label, String text) async {
    final field = find.widgetWithText(TextFormField, label);
    await waitFor(field);
    await enterText(field, text);
    await pump();
  }

  Future<void> signIn(String password) async {
    await fill('Email', 'ada@example.com');
    await fill('Password', password);
    await tapOn(find.widgetWithText(FilledButton, 'Login'));
  }

  Future<void> addExpense(String name, String amount) async {
    await tapOn(find.byTooltip('Create'));
    await fill('What for', name);
    await fill('Amount', amount);
    await tapOn(find.text('Save'));
  }
}
