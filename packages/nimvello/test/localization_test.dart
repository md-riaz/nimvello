import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nimvello/nimvello.dart';
import 'package:nimvello/testing.dart';

/// The app's `lang/` folder.
const _files = {
  'lang/en.json': {
    'greeting': 'Hello',
    'posts': {'created': ':name wrote :names posts at 10:30', 'none': 'None'},
  },
  'lang/bn.json': {
    'greeting': 'হ্যালো',
    'validation': {'min': 'কমপক্ষে :min অক্ষর'},
  },
};

class _App extends StatelessWidget {
  const _App();

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      locale: Nimvello.locale,
      supportedLocales: Nimvello.supportedLocales,
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: const _Page(),
    );
  }
}

/// Const and without a context to watch: only a full rebuild reaches it.
class _Page extends StatelessWidget {
  const _Page();

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text('greeting'.trans()),
        Text(MaterialLocalizations.of(context).cancelButtonLabel),
      ],
    );
  }
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  final loaded = <String>[];

  setUp(() {
    loaded.clear();
    binding.platformDispatcher.localesTestValue = const [Locale('fr', 'FR')];
    binding.defaultBinaryMessenger.setMockMessageHandler('flutter/assets', (
      message,
    ) async {
      final path = utf8.decode(Uint8List.sublistView(message!));
      loaded.add(path);
      final file = _files[path];
      return file == null
          ? null
          : ByteData.sublistView(utf8.encode(jsonEncode(file)));
    });
  });
  tearDown(() async {
    binding.platformDispatcher.clearLocalesTestValue();
    await Nimvello.reset();
  });

  Future<void> boot({NimvelloStorage? storage}) =>
      Nimvello.testBoot(locales: ['en', 'bn'], storage: storage);

  test('an app without locales loads nothing', () async {
    await Nimvello.testBoot();
    expect(loaded, isEmpty);
    expect(Nimvello.locale, isNull);
    expect(Nimvello.supportedLocales, const [Locale('en', 'US')]);
    expect('greeting'.trans(), 'greeting');
    expect(Nimvello.validator.required(''), 'This field is required.');
    expect(Nimvello.validator.max('abc', 2), 'Maximum length is 2.');
  });

  test('texts are read by nested key, with placeholders filled', () async {
    await boot();
    expect(loaded, _files.keys);
    expect('greeting'.trans(), 'Hello');
    expect('posts.none'.trans(), 'None');
    expect(
      'posts.created'.trans({'name': 'Ada', 'names': 3}),
      'Ada wrote 3 posts at 10:30',
    );
  });

  test('a missing text falls back to the first locale, then the key', () async {
    await boot();
    await Nimvello.setLocale('bn');
    expect('greeting'.trans(), 'হ্যালো');
    expect('posts.none'.trans(), 'None');
    expect('posts.gone'.trans(), 'posts.gone');
  });

  test('an app translates the validator messages', () async {
    await boot();
    expect(Nimvello.validator.min('abc', 8), 'Minimum length is 8.');
    await Nimvello.setLocale('bn');
    expect(Nimvello.validator.min('abc', 8), 'কমপক্ষে 8 অক্ষর');
    expect(Nimvello.validator.required(''), 'This field is required.');
    expect(Nimvello.validator.min('abc', 8, message: 'Short'), 'Short');
  });

  test('starts with the language of the device, else the first', () async {
    await boot();
    expect(Nimvello.locale, const Locale('en'));

    binding.platformDispatcher.localesTestValue = const [
      Locale('fr', 'FR'),
      Locale('bn', 'BD'),
    ];
    await boot();
    expect(Nimvello.locale, const Locale('bn'));
  });

  test('the chosen locale is kept for the next start', () async {
    final storage = FakeStorage();
    await boot(storage: storage);
    await Nimvello.setLocale('bn');
    await boot(storage: storage);
    expect(Nimvello.locale, const Locale('bn'));
    expect('greeting'.trans(), 'হ্যালো');
  });

  test('a locale outside the config is refused', () async {
    await boot();
    await expectLater(Nimvello.setLocale('de'), throwsArgumentError);
    expect(Nimvello.locale, const Locale('en'));
  });

  testWidgets('switching the locale rebuilds const pages and Material texts', (
    tester,
  ) async {
    await boot();
    await tester.pumpWidget(const _App());
    expect(find.text('Hello'), findsOneWidget);
    expect(find.text('Cancel'), findsOneWidget);

    await Nimvello.setLocale('bn');
    await tester.pump();
    expect(find.text('হ্যালো'), findsOneWidget);
    expect(find.text('Hello'), findsNothing);
    expect(find.text('Cancel'), findsNothing);
  });

  testWidgets('Nimvello.locale is reactive', (tester) async {
    await boot();
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        // The rule can't see the Rx behind a static getter.
        // ignore: nimvello_lints/obx_with_no_reads
        child: Obx(() => Text('${Nimvello.locale}')),
      ),
    );
    expect(find.text('en'), findsOneWidget);
    await Nimvello.setLocale('bn');
    await tester.pump();
    expect(find.text('bn'), findsOneWidget);
  });
}
