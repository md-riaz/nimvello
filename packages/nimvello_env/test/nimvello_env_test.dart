import 'package:flutter/foundation.dart' show FlutterError;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:nimvello_core/nimvello_core.dart';
import 'package:nimvello_env/nimvello_env.dart';

void main() {
  group('parseEnv', () {
    test('ignores blank lines and full-line comments', () {
      final result = parseEnv('''
# this is a comment
FOO=bar

# another comment
BAZ=qux
''');
      expect(result, {'FOO': 'bar', 'BAZ': 'qux'});
    });

    test('strips an optional leading "export " prefix', () {
      final result = parseEnv('export FOO=bar\nexport   BAZ=qux');
      expect(result, {'FOO': 'bar', 'BAZ': 'qux'});
    });

    test('strips matching single quotes literally (no escape processing)', () {
      // A plain (non-raw) Dart string: `\\n` and `\\\"` each collapse to the
      // two literal characters backslash+n / backslash+quote, which is
      // exactly the raw .env text parseEnv should see -- and, since this is
      // a *single*-quoted .env value, pass through completely unprocessed.
      final content = "FOO='bar \\n baz \\\" qux'";
      final result = parseEnv(content);
      expect(result['FOO'], r'bar \n baz \" qux');
    });

    test('strips matching double quotes and interprets escapes', () {
      final result = parseEnv(r'FOO="line1\nline2\ttabbed\"quoted\"\\slash"');
      expect(result['FOO'], 'line1\nline2\ttabbed"quoted"\\slash');
    });

    test('strips a trailing inline comment on unquoted values', () {
      final result = parseEnv('FOO=bar # this is a comment');
      expect(result['FOO'], 'bar');
    });

    test('does not strip a "#" that is part of a quoted value', () {
      final result = parseEnv('FOO="bar # not a comment"');
      expect(result['FOO'], 'bar # not a comment');
    });

    test('strips an inline comment that follows a closing double quote', () {
      final result = parseEnv('FOO="bar" # comment');
      expect(result['FOO'], 'bar');
    });

    test('strips an inline comment that follows a closing single quote', () {
      final result = parseEnv("FOO='baz' # c");
      expect(result['FOO'], 'baz');
    });

    test('strips a trailing inline comment on an unquoted value (X=y # c)', () {
      final result = parseEnv('X=y # c');
      expect(result['X'], 'y');
    });

    test('skips malformed lines instead of throwing', () {
      final result = parseEnv('''
this is not valid
=noKey
1BAD=starts-with-digit
FOO=bar
''');
      expect(result, {'FOO': 'bar'});
    });

    test('later duplicate keys override earlier ones', () {
      final result = parseEnv('FOO=first\nFOO=second');
      expect(result['FOO'], 'second');
    });

    test('trims unquoted values', () {
      final result = parseEnv('FOO=   bar   ');
      expect(result['FOO'], 'bar');
    });
  });

  group('NimvelloEnv', () {
    tearDown(NimvelloEnv.reset);

    test('get returns the value or fallback', () {
      NimvelloEnv.loadFromMap({'FOO': 'bar'});
      expect(NimvelloEnv.get('FOO'), 'bar');
      expect(NimvelloEnv.get('MISSING'), isNull);
      expect(NimvelloEnv.get('MISSING', fallback: 'default'), 'default');
    });

    test('require returns the value or throws StateError when absent', () {
      NimvelloEnv.loadFromMap({'FOO': 'bar', 'EMPTY': ''});
      expect(NimvelloEnv.require('FOO'), 'bar');
      expect(() => NimvelloEnv.require('MISSING'), throwsStateError);
      expect(() => NimvelloEnv.require('EMPTY'), throwsStateError);
    });

    test('has reflects presence of a non-empty value', () {
      NimvelloEnv.loadFromMap({'FOO': 'bar', 'EMPTY': ''});
      expect(NimvelloEnv.has('FOO'), isTrue);
      expect(NimvelloEnv.has('EMPTY'), isFalse);
      expect(NimvelloEnv.has('MISSING'), isFalse);
    });

    test('getBool recognizes truthy variants case-insensitively', () {
      NimvelloEnv.loadFromMap({
        'A': 'true',
        'B': '1',
        'C': 'yes',
        'D': 'on',
        'E': 'TRUE',
        'F': 'false',
        'G': '0',
        'H': 'nah',
      });
      expect(NimvelloEnv.getBool('A'), isTrue);
      expect(NimvelloEnv.getBool('B'), isTrue);
      expect(NimvelloEnv.getBool('C'), isTrue);
      expect(NimvelloEnv.getBool('D'), isTrue);
      expect(NimvelloEnv.getBool('E'), isTrue);
      expect(NimvelloEnv.getBool('F'), isFalse);
      expect(NimvelloEnv.getBool('G'), isFalse);
      expect(NimvelloEnv.getBool('H'), isFalse);
      expect(NimvelloEnv.getBool('MISSING'), isFalse);
      expect(NimvelloEnv.getBool('MISSING', fallback: true), isTrue);
    });

    test('getInt parses ints and falls back otherwise', () {
      NimvelloEnv.loadFromMap({'PORT': '8080', 'BAD': 'nope'});
      expect(NimvelloEnv.getInt('PORT'), 8080);
      expect(NimvelloEnv.getInt('MISSING'), isNull);
      expect(NimvelloEnv.getInt('MISSING', fallback: 42), 42);
      expect(NimvelloEnv.getInt('BAD', fallback: 7), 7);
    });

    test('getDouble parses doubles and falls back otherwise', () {
      NimvelloEnv.loadFromMap({'RATE': '1.5', 'BAD': 'nope'});
      expect(NimvelloEnv.getDouble('RATE'), 1.5);
      expect(NimvelloEnv.getDouble('MISSING'), isNull);
      expect(NimvelloEnv.getDouble('MISSING', fallback: 2.5), 2.5);
      expect(NimvelloEnv.getDouble('BAD', fallback: 9.9), 9.9);
    });

    test('all is unmodifiable and reflects loaded values', () {
      NimvelloEnv.loadFromMap({'FOO': 'bar'});
      final all = NimvelloEnv.all;
      expect(all, {'FOO': 'bar'});
      expect(() => all['NEW'] = 'value', throwsUnsupportedError);
    });

    test('reset clears loaded values and isLoaded', () {
      NimvelloEnv.loadFromMap({'FOO': 'bar'});
      expect(NimvelloEnv.isLoaded, isTrue);
      NimvelloEnv.reset();
      expect(NimvelloEnv.isLoaded, isFalse);
      expect(NimvelloEnv.all, isEmpty);
      expect(NimvelloEnv.get('FOO'), isNull);
    });

    test('loadFromMap without merge replaces prior values', () {
      NimvelloEnv.loadFromMap({'FOO': 'bar', 'KEEP': 'no'});
      NimvelloEnv.loadFromMap({'FOO': 'baz'});
      expect(NimvelloEnv.get('FOO'), 'baz');
      expect(NimvelloEnv.get('KEEP'), isNull);
    });

    test('loadFromMap with merge: true merges over prior values', () {
      NimvelloEnv.loadFromMap({'FOO': 'bar', 'KEEP': 'yes'});
      NimvelloEnv.loadFromMap({'FOO': 'baz'}, merge: true);
      expect(NimvelloEnv.get('FOO'), 'baz');
      expect(NimvelloEnv.get('KEEP'), 'yes');
    });

    test('loadFromString parses and stores parsed values', () {
      NimvelloEnv.loadFromString('FOO=bar\nBAZ=qux');
      expect(NimvelloEnv.get('FOO'), 'bar');
      expect(NimvelloEnv.get('BAZ'), 'qux');
      expect(NimvelloEnv.isLoaded, isTrue);
    });

    test('loadFromString merge: true merges over prior values', () {
      NimvelloEnv.loadFromString('FOO=bar\nKEEP=yes');
      NimvelloEnv.loadFromString('FOO=baz', merge: true);
      expect(NimvelloEnv.get('FOO'), 'baz');
      expect(NimvelloEnv.get('KEEP'), 'yes');
    });
  });

  group('NimvelloEnv.pickFor / pick', () {
    tearDown(NimvelloEnv.reset);

    test('returns the per-environment value when supplied', () {
      final value = NimvelloEnv.pickFor(
        NimvelloEnvironment.staging,
        dev: 'dev-url',
        staging: 'staging-url',
        prod: 'prod-url',
      );
      expect(value, 'staging-url');
    });

    test('staging/prod fall back to dev when not supplied', () {
      expect(
        NimvelloEnv.pickFor(NimvelloEnvironment.staging, dev: 'dev-url'),
        'dev-url',
      );
      expect(
        NimvelloEnv.pickFor(NimvelloEnvironment.prod, dev: 'dev-url'),
        'dev-url',
      );
    });

    test('dev environment always returns dev', () {
      expect(
        NimvelloEnv.pickFor(
          NimvelloEnvironment.dev,
          dev: 'dev-url',
          staging: 'staging-url',
        ),
        'dev-url',
      );
    });
  });

  group('NimvelloEnvironment.parse', () {
    test('recognizes canonical names and aliases case-insensitively', () {
      expect(NimvelloEnvironment.parse('dev'), NimvelloEnvironment.dev);
      expect(NimvelloEnvironment.parse('DEV'), NimvelloEnvironment.dev);
      expect(NimvelloEnvironment.parse('development'), NimvelloEnvironment.dev);
      expect(NimvelloEnvironment.parse('staging'), NimvelloEnvironment.staging);
      expect(NimvelloEnvironment.parse('Stag'), NimvelloEnvironment.staging);
      expect(NimvelloEnvironment.parse('prod'), NimvelloEnvironment.prod);
      expect(NimvelloEnvironment.parse('PRODUCTION'), NimvelloEnvironment.prod);
    });

    test(
      'falls back to the given fallback (default dev) for unknown input',
      () {
        expect(NimvelloEnvironment.parse(null), NimvelloEnvironment.dev);
        expect(NimvelloEnvironment.parse(''), NimvelloEnvironment.dev);
        expect(NimvelloEnvironment.parse('nonsense'), NimvelloEnvironment.dev);
        expect(
          NimvelloEnvironment.parse(
            'nonsense',
            fallback: NimvelloEnvironment.prod,
          ),
          NimvelloEnvironment.prod,
        );
      },
    );
  });

  group('NimvelloEnv.load', () {
    tearDown(NimvelloEnv.reset);

    test('resolves base + flavor assets and merges flavor over base', () async {
      final bundle = _FakeAssetBundle({
        'assets/env/.env': 'SHARED=base\nAPI_URL=https://dev.example.test',
        'assets/env/.env.staging':
            'API_URL=https://staging.example.test\nSTAGING_ONLY=yes',
      });

      await NimvelloEnv.load(
        environment: NimvelloEnvironment.staging,
        bundle: bundle,
      );

      expect(NimvelloEnv.get('SHARED'), 'base');
      expect(NimvelloEnv.get('API_URL'), 'https://staging.example.test');
      expect(NimvelloEnv.get('STAGING_ONLY'), 'yes');
    });

    test('a missing flavor asset is tolerated', () async {
      final bundle = _FakeAssetBundle({'assets/env/.env': 'SHARED=base'});

      await NimvelloEnv.load(
        environment: NimvelloEnvironment.prod,
        bundle: bundle,
      );

      expect(NimvelloEnv.get('SHARED'), 'base');
      expect(NimvelloEnv.isLoaded, isTrue);
    });

    test('a missing base asset is also tolerated', () async {
      final bundle = _FakeAssetBundle({
        'assets/env/.env.dev': 'ONLY=dev-value',
      });

      await NimvelloEnv.load(
        environment: NimvelloEnvironment.dev,
        bundle: bundle,
      );

      expect(NimvelloEnv.get('ONLY'), 'dev-value');
    });

    test('an explicit asset path is loaded exactly as given', () async {
      final bundle = _FakeAssetBundle({'assets/custom.env': 'CUSTOM=1'});

      await NimvelloEnv.load(asset: 'assets/custom.env', bundle: bundle);

      expect(NimvelloEnv.get('CUSTOM'), '1');
    });

    test('an explicit missing asset surfaces its error', () async {
      final bundle = _FakeAssetBundle({});

      expect(
        () => NimvelloEnv.load(asset: 'assets/missing.env', bundle: bundle),
        throwsA(anything),
      );
    });

    test(
      'accepts the long-form flavor filename (.env.production) for prod',
      () async {
        final bundle = _FakeAssetBundle({
          'assets/env/.env': 'API_URL=https://base.example.test',
          'assets/env/.env.production': 'API_URL=https://prod.example.test',
        });

        await NimvelloEnv.load(
          environment: NimvelloEnvironment.prod,
          bundle: bundle,
        );

        expect(NimvelloEnv.get('API_URL'), 'https://prod.example.test');
      },
    );

    test(
      'accepts the long-form flavor filename (.env.development) for dev',
      () async {
        final bundle = _FakeAssetBundle({
          'assets/env/.env': 'API_URL=https://base.example.test',
          'assets/env/.env.development': 'API_URL=https://dev.example.test',
        });

        await NimvelloEnv.load(
          environment: NimvelloEnvironment.dev,
          bundle: bundle,
        );

        expect(NimvelloEnv.get('API_URL'), 'https://dev.example.test');
      },
    );

    test('still accepts the short-form flavor filename (.env.prod)', () async {
      final bundle = _FakeAssetBundle({
        'assets/env/.env.prod': 'API_URL=https://prod-short.example.test',
      });

      await NimvelloEnv.load(
        environment: NimvelloEnvironment.prod,
        bundle: bundle,
      );

      expect(NimvelloEnv.get('API_URL'), 'https://prod-short.example.test');
    });

    test('loads only the first matching flavor candidate, not both '
        '(short form wins over long form when both exist)', () async {
      final bundle = _FakeAssetBundle({
        'assets/env/.env.prod': 'API_URL=https://short.example.test',
        'assets/env/.env.production': 'API_URL=https://long.example.test',
      });

      await NimvelloEnv.load(
        environment: NimvelloEnvironment.prod,
        bundle: bundle,
      );

      expect(NimvelloEnv.get('API_URL'), 'https://short.example.test');
    });
  });

  group('NimvelloEnv.current', () {
    tearDown(NimvelloEnv.reset);

    test('current is directly settable (mockable) without a compile-time '
        'define', () {
      NimvelloEnv.current = NimvelloEnvironment.prod;
      expect(NimvelloEnv.current, NimvelloEnvironment.prod);
      expect(NimvelloEnv.isProd, isTrue);
    });

    test('load(environment: ...) updates current to match', () async {
      final bundle = _FakeAssetBundle({
        'assets/env/.env.staging': 'API_URL=https://staging.example.test',
      });

      await NimvelloEnv.load(
        environment: NimvelloEnvironment.staging,
        bundle: bundle,
      );

      expect(NimvelloEnv.current, NimvelloEnvironment.staging);
      expect(NimvelloEnv.isStaging, isTrue);
      expect(
        NimvelloEnv.pick(dev: 'dev-value', staging: 'staging-value'),
        'staging-value',
      );
    });

    test('loadFromString(..., environment: ...) updates current to match', () {
      NimvelloEnv.loadFromString(
        'FOO=bar',
        environment: NimvelloEnvironment.staging,
      );

      expect(NimvelloEnv.current, NimvelloEnvironment.staging);
      expect(NimvelloEnv.isStaging, isTrue);
      expect(
        NimvelloEnv.pick(dev: 'dev-value', staging: 'staging-value'),
        'staging-value',
      );
    });

    test('reset() clears the current override so it re-resolves to the '
        'compile-time default', () {
      NimvelloEnv.current = NimvelloEnvironment.staging;
      expect(NimvelloEnv.current, NimvelloEnvironment.staging);

      NimvelloEnv.reset();

      // No NIMVELLO_ENV compile-time define is set for this test run, so
      // the compile-time default (dev) is what current re-resolves to --
      // it must not still be stuck on staging.
      expect(NimvelloEnv.current, isNot(NimvelloEnvironment.staging));
      expect(NimvelloEnv.current, NimvelloEnvironment.dev);
    });
  });

  group('NimvelloEnvPlugin', () {
    setUp(() => Get.testMode = true);
    tearDown(() {
      Get.reset();
      NimvelloEnv.reset();
    });

    test('register() loads env via the injected bundle/environment and puts a '
        'resolvable NimvelloEnvService', () async {
      final bundle = _FakeAssetBundle({
        'assets/env/.env.staging': 'API_URL=https://staging.example.test',
      });

      const config = _Config();
      final context = NimvelloContext(config);

      final plugin = NimvelloEnvPlugin(
        environment: NimvelloEnvironment.staging,
        bundle: bundle,
      );
      await plugin.register(context);

      expect(NimvelloEnv.get('API_URL'), 'https://staging.example.test');
      final service = Get.find<NimvelloEnvService>();
      expect(service.environment, NimvelloEnvironment.staging);
      expect(service.get('API_URL'), 'https://staging.example.test');
    });

    test('register() does not throw when loadIfNeeded is true and no assets '
        'exist -- boot continues without crashing', () async {
      const config = _Config();
      final context = NimvelloContext(config);

      final plugin = NimvelloEnvPlugin(asset: 'assets/definitely-missing.env');

      await plugin.register(context);

      expect(Get.find<NimvelloEnvService>(), isA<NimvelloEnvService>());
    });

    test('register() with loadIfNeeded: false does not call load, but still '
        'registers the service', () async {
      const config = _Config();
      final context = NimvelloContext(config);

      final plugin = NimvelloEnvPlugin(loadIfNeeded: false);
      await plugin.register(context);

      expect(NimvelloEnv.isLoaded, isFalse);
      expect(Get.find<NimvelloEnvService>(), isA<NimvelloEnvService>());
    });

    test(
      'register() skips loading when NimvelloEnv is already loaded',
      () async {
        NimvelloEnv.loadFromMap({'ALREADY': 'loaded'});

        const config = _Config();
        final context = NimvelloContext(config);

        final plugin = NimvelloEnvPlugin(
          asset: 'assets/definitely-missing.env',
        );
        await plugin.register(context);

        // Still loaded with the pre-existing value -- the plugin didn't
        // attempt (and fail/override via) its own load call.
        expect(NimvelloEnv.get('ALREADY'), 'loaded');
      },
    );
  });
}

/// A minimal in-memory [AssetBundle] for tests, backed by a fixed map of
/// asset key -> string content. Throws a [FlutterError] for unknown keys,
/// matching the "throws if not found" contract real asset bundles follow.
class _FakeAssetBundle extends AssetBundle {
  final Map<String, String> _assets;

  _FakeAssetBundle(this._assets);

  @override
  Future<ByteData> load(String key) async {
    final content = _assets[key];
    if (content == null) {
      throw FlutterError('Fake asset not found: $key');
    }
    final bytes = Uint8List.fromList(content.codeUnits);
    return ByteData.sublistView(bytes);
  }

  @override
  Future<String> loadString(String key, {bool cache = true}) async {
    final content = _assets[key];
    if (content == null) {
      throw FlutterError('Fake asset not found: $key');
    }
    return content;
  }
}

class _Config implements NimvelloCoreConfig {
  const _Config();

  @override
  T? extension<T extends NimvelloConfigExtension>() => null;
}
