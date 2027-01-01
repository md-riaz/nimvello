import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:nimvello/nimvello.dart' hide FormData;
import 'package:nimvello_offline/nimvello_offline.dart';
import 'package:nimvello_storage/testing.dart';

void main() {
  setUp(() {
    Get.testMode = true;
    FlutterSecureStorage.setMockInitialValues({});
  });

  tearDown(() {
    Get.reset();
  });

  group('ConnectivityService', () {
    test('reflects initial state and updates on stream events', () async {
      final source = ToggleConnectivitySource(online: true);
      final service = await ConnectivityService(source).init();

      expect(service.isOnline.value, isTrue);

      source.setOnline(false);
      await Future<void>.delayed(Duration.zero);
      expect(service.isOnline.value, isFalse);

      source.setOnline(true);
      await Future<void>.delayed(Duration.zero);
      expect(service.isOnline.value, isTrue);

      service.onClose();
    });

    test(
      'fires onOnline callbacks only on offline -> online transition',
      () async {
        final source = ToggleConnectivitySource(online: false);
        final service = await ConnectivityService(source).init();

        var calls = 0;
        service.onOnline(() async {
          calls += 1;
        });

        // Already offline -> offline is not a transition (and setOnline is a
        // no-op here since the value isn't actually changing).
        source.setOnline(false);
        await Future<void>.delayed(Duration.zero);
        expect(calls, 0);

        source.setOnline(true);
        await Future<void>.delayed(Duration.zero);
        expect(calls, 1);

        // online -> online is not a transition (and setOnline is a no-op).
        source.setOnline(true);
        await Future<void>.delayed(Duration.zero);
        expect(calls, 1);

        service.onClose();
      },
    );
  });

  group('OfflineRequestQueue', () {
    test('enqueue persists and survives reload via a fresh queue', () async {
      SharedPreferences.setMockInitialValues({});
      final storage = await StorageService().init();
      final api = await _apiService(
        (_) => _jsonResponse(200, {'success': true}),
      );

      final queue = await OfflineRequestQueue(
        storage: storage,
        api: api,
      ).load();
      await queue.enqueue(
        OfflineRequest(
          id: '1',
          method: 'POST',
          path: '/notes',
          data: {'title': 'Buy milk'},
          createdAt: DateTime(2026, 1, 1),
        ),
      );

      expect(queue.pending, hasLength(1));

      // A fresh queue instance over the same (mocked) SharedPreferences
      // storage should restore the persisted item.
      final reloaded = await OfflineRequestQueue(
        storage: storage,
        api: api,
      ).load();
      await reloaded.load();
      expect(reloaded.pending, hasLength(1));
      expect(reloaded.pending.single.path, '/notes');
      expect(reloaded.pending.single.data, {'title': 'Buy milk'});
    });

    test(
      'flush replays queued writes and empties the queue on success',
      () async {
        SharedPreferences.setMockInitialValues({});
        final storage = await StorageService().init();
        final receivedPaths = <String>[];
        final api = await _apiService((options) {
          receivedPaths.add(options.path);
          return _jsonResponse(200, {'success': true});
        });

        final queue = await OfflineRequestQueue(
          storage: storage,
          api: api,
        ).load();
        await queue.enqueue(
          OfflineRequest(
            id: '1',
            method: 'POST',
            path: '/notes',
            data: {'title': 'first'},
            createdAt: DateTime(2026, 1, 1),
          ),
        );
        await queue.enqueue(
          OfflineRequest(
            id: '2',
            method: 'PUT',
            path: '/notes/1',
            data: {'title': 'second'},
            createdAt: DateTime(2026, 1, 1),
          ),
        );

        await queue.flush();

        expect(receivedPaths, ['/notes', '/notes/1']);
        expect(queue.pending, isEmpty);
        // Persisted state reflects the empty queue too.
        final reloaded = await OfflineRequestQueue(
          storage: storage,
          api: api,
        ).load();
        expect(reloaded.pending, isEmpty);
      },
    );

    test('flush keeps items when the API call fails', () async {
      SharedPreferences.setMockInitialValues({});
      final storage = await StorageService().init();
      final api = await _apiService(
        (_) => ResponseBody.fromString('Server exploded', 500),
      );

      final queue = await OfflineRequestQueue(
        storage: storage,
        api: api,
      ).load();
      await queue.enqueue(
        OfflineRequest(
          id: '1',
          method: 'POST',
          path: '/notes',
          data: {'title': 'first'},
          createdAt: DateTime(2026, 1, 1),
        ),
      );

      await queue.flush();

      expect(queue.pending, hasLength(1));
    });

    test(
      'flush discards a 4xx (poison-pill) request and replays the rest',
      () async {
        SharedPreferences.setMockInitialValues({});
        final storage = await StorageService().init();
        final receivedPaths = <String>[];
        final api = await _apiService((options) {
          receivedPaths.add(options.path);
          if (options.path == '/notes/bad') {
            return _jsonResponse(422, {'message': 'Validation failed'});
          }
          return _jsonResponse(200, {'success': true});
        });

        final queue = await OfflineRequestQueue(
          storage: storage,
          api: api,
        ).load();
        await queue.enqueue(
          OfflineRequest(
            id: '1',
            method: 'POST',
            path: '/notes/bad',
            data: {'title': 'first'},
            createdAt: DateTime(2026, 1, 1),
          ),
        );
        await queue.enqueue(
          OfflineRequest(
            id: '2',
            method: 'PUT',
            path: '/notes/1',
            data: {'title': 'second'},
            createdAt: DateTime(2026, 1, 1),
          ),
        );

        await queue.flush();

        expect(receivedPaths, ['/notes/bad', '/notes/1']);
        expect(queue.pending, isEmpty);
        final reloaded = await OfflineRequestQueue(
          storage: storage,
          api: api,
        ).load();
        expect(reloaded.pending, isEmpty);
      },
    );

    test(
      'flush keeps a request on transient 408/429 but discards a 400',
      () async {
        final receivedPaths = <String>[];
        final statusCodes = <String, int>{
          '/notes/timeout': 408,
          '/notes/rate-limited': 429,
          '/notes/bad': 400,
        };
        final api = await _apiService((options) {
          receivedPaths.add(options.path);
          final statusCode = statusCodes[options.path]!;
          return _jsonResponse(statusCode, {'message': 'nope'});
        });

        // Each sub-case gets its own storage so persisted state from one
        // queue can't leak into the next via a shared storage key.

        // 408: transient, must be kept.
        SharedPreferences.setMockInitialValues({});
        final timeoutQueue = await OfflineRequestQueue(
          storage: await StorageService().init(),
          api: api,
        ).load();
        await timeoutQueue.enqueue(
          OfflineRequest(
            id: '1',
            method: 'POST',
            path: '/notes/timeout',
            data: {'title': 'first'},
            createdAt: DateTime(2026, 1, 1),
          ),
        );
        await timeoutQueue.flush();
        expect(timeoutQueue.pending, hasLength(1));

        // 429: transient, must be kept.
        SharedPreferences.setMockInitialValues({});
        final rateLimitedQueue = await OfflineRequestQueue(
          storage: await StorageService().init(),
          api: api,
        ).load();
        await rateLimitedQueue.enqueue(
          OfflineRequest(
            id: '2',
            method: 'POST',
            path: '/notes/rate-limited',
            data: {'title': 'second'},
            createdAt: DateTime(2026, 1, 1),
          ),
        );
        await rateLimitedQueue.flush();
        expect(rateLimitedQueue.pending, hasLength(1));

        // 400: permanent, must be discarded.
        SharedPreferences.setMockInitialValues({});
        final badQueue = await OfflineRequestQueue(
          storage: await StorageService().init(),
          api: api,
        ).load();
        await badQueue.enqueue(
          OfflineRequest(
            id: '3',
            method: 'POST',
            path: '/notes/bad',
            data: {'title': 'third'},
            createdAt: DateTime(2026, 1, 1),
          ),
        );
        await badQueue.flush();
        expect(badQueue.pending, isEmpty);

        expect(receivedPaths, [
          '/notes/timeout',
          '/notes/rate-limited',
          '/notes/bad',
        ]);
      },
    );

    test(
      'flush halts and keeps the queue intact on a 5xx server error',
      () async {
        SharedPreferences.setMockInitialValues({});
        final storage = await StorageService().init();
        final receivedPaths = <String>[];
        final api = await _apiService((options) {
          receivedPaths.add(options.path);
          return ResponseBody.fromString('Server exploded', 500);
        });

        final queue = await OfflineRequestQueue(
          storage: storage,
          api: api,
        ).load();
        await queue.enqueue(
          OfflineRequest(
            id: '1',
            method: 'POST',
            path: '/notes',
            data: {'title': 'first'},
            createdAt: DateTime(2026, 1, 1),
          ),
        );
        await queue.enqueue(
          OfflineRequest(
            id: '2',
            method: 'POST',
            path: '/notes/2',
            data: {'title': 'second'},
            createdAt: DateTime(2026, 1, 1),
          ),
        );

        await queue.flush();

        expect(receivedPaths, ['/notes']);
        expect(queue.pending, hasLength(2));
      },
    );

    test('replays and persists a non-Map (List) payload correctly', () async {
      SharedPreferences.setMockInitialValues({});
      final storage = await StorageService().init();
      final receivedData = <Object?>[];
      final api = await _apiService((options) {
        receivedData.add(options.data);
        return _jsonResponse(200, {'success': true});
      });

      final queue = await OfflineRequestQueue(
        storage: storage,
        api: api,
      ).load();
      await queue.enqueue(
        OfflineRequest(
          id: '1',
          method: 'POST',
          path: '/notes/bulk',
          data: ['first', 'second'],
          createdAt: DateTime(2026, 1, 1),
        ),
      );

      // Round-trip through persist/reload before replaying.
      final reloaded = await OfflineRequestQueue(
        storage: storage,
        api: api,
      ).load();
      expect(reloaded.pending, hasLength(1));
      expect(reloaded.pending.single.data, ['first', 'second']);

      await reloaded.flush();

      expect(receivedData.single, ['first', 'second']);
      expect(reloaded.pending, isEmpty);
    });
  });

  group('OfflineQueueInterceptor', () {
    test('excludes auth endpoints from queuing', () async {
      SharedPreferences.setMockInitialValues({});
      final storage = await StorageService().init();
      final api = await _apiService(
        (_) => _jsonResponse(200, {'success': true}),
      );
      final queue = await OfflineRequestQueue(
        storage: storage,
        api: api,
      ).load();
      final interceptor = OfflineQueueInterceptor(
        queue,
        excludedPaths: {'/auth/login', '/auth/logout'},
      );

      for (final path in ['/auth/login', '/auth/logout']) {
        final err = DioException(
          type: DioExceptionType.connectionError,
          requestOptions: RequestOptions(
            path: path,
            method: 'POST',
            data: {'email': 'a', 'password': 'b'},
          ),
        );
        interceptor.onError(err, _NoopErrorHandler());
      }

      // The enqueue call (if any) is fire-and-forget; give it a chance to
      // run before asserting it never happened.
      await pumpEventQueue();
      expect(queue.pending, isEmpty);
    });

    test('does not queue a request with a non-serializable body', () async {
      SharedPreferences.setMockInitialValues({});
      final storage = await StorageService().init();
      final api = await _apiService(
        (_) => _jsonResponse(200, {'success': true}),
      );
      final queue = await OfflineRequestQueue(
        storage: storage,
        api: api,
      ).load();
      final interceptor = OfflineQueueInterceptor(queue);

      final err = DioException(
        type: DioExceptionType.connectionError,
        requestOptions: RequestOptions(
          path: '/uploads',
          method: 'POST',
          data: FormData(),
        ),
      );
      interceptor.onError(err, _NoopErrorHandler());

      await pumpEventQueue();
      expect(queue.pending, isEmpty);
    });

    test('a replay that fails again during flush is not re-enqueued', () async {
      SharedPreferences.setMockInitialValues({});
      final storage = await StorageService().init();
      final api = await _apiService((options) {
        throw DioException(
          requestOptions: options,
          type: DioExceptionType.connectionError,
        );
      });

      final queue = await OfflineRequestQueue(
        storage: storage,
        api: api,
      ).load();
      final interceptor = OfflineQueueInterceptor(queue);
      // Attach the interceptor to the same Dio instance the queue replays
      // through, so a failed replay runs through onError just like a
      // real request would.
      api.addInterceptor(interceptor);

      await queue.enqueue(
        OfflineRequest(
          id: '1',
          method: 'POST',
          path: '/notes',
          data: {'title': 'first'},
          createdAt: DateTime(2026, 1, 1),
        ),
      );
      expect(queue.pending, hasLength(1));

      await queue.flush();

      // The replay failed with a connection error (still offline), so
      // flush halts and keeps the original item — but the interceptor
      // must not have queued a second copy of it while isFlushing was true.
      expect(queue.pending, hasLength(1));
      expect(queue.pending.single.id, '1');
    });
  });

  group('unsent writes of an expired session', () {
    late FakeStorage storage;
    late _Server server;
    late ToggleConnectivitySource source;

    Future<void> start({bool online = true}) async {
      source = ToggleConnectivitySource(online: online);
      await Nimvello.testBoot(
        storage: storage,
        plugins: [
          server,
          NimvelloOfflinePlugin(source: source),
        ],
      );
    }

    Future<void> signIn(int? id) async {
      await Nimvello.login({'id': id});
      await pumpEventQueue();
    }

    /// Signs user 1 in, who writes a note while the server is out of reach.
    Future<void> writeOffline({int? user = 1}) async {
      await signIn(user);
      server.reachable = false;
      source.setOnline(false);
      await expectLater(
        Nimvello.api.post<Object?>('/notes', data: {'title': 'Milk'}),
        throwsA(isA<ApiException>()),
      );
      await pumpEventQueue();
      server.reachable = true;
      expect(NimvelloOffline.queue.pending, hasLength(1));
    }

    Future<void> reconnectWithExpiredToken() async {
      server.validToken = null;
      source.setOnline(true);
      await pumpEventQueue();
      expect(Nimvello.auth.sessionExpired, isTrue);
      expect(Nimvello.auth.check, isFalse);
    }

    setUp(() async {
      storage = FakeStorage();
      server = _Server();
      await start();
    });

    test('are sent when the same user signs in again', () async {
      await writeOffline();
      await reconnectWithExpiredToken();
      expect(NimvelloOffline.queue.pending, hasLength(1));

      // A guest can't send them.
      await NimvelloOffline.queue.flush();
      expect(NimvelloOffline.queue.pending, hasLength(1));

      await signIn(1);
      expect(server.writes.single.$1, 1);
      expect(server.writes.single.$2, {'title': 'Milk'});
      expect(NimvelloOffline.queue.pending, isEmpty);
      expect(Nimvello.auth.check, isTrue);
    });

    test('are dropped when another user signs in', () async {
      await writeOffline();
      await reconnectWithExpiredToken();

      await signIn(2);
      expect(NimvelloOffline.queue.pending, isEmpty);
      await Nimvello.logout();
      await signIn(1);
      expect(server.writes, isEmpty);
    });

    test('survive a restart before the next login', () async {
      await writeOffline();
      await reconnectWithExpiredToken();

      await start();
      await pumpEventQueue();
      expect(Nimvello.auth.check, isFalse);
      expect(NimvelloOffline.queue.pending, hasLength(1));

      await signIn(1);
      expect(server.writes.single.$1, 1);
      expect(NimvelloOffline.queue.pending, isEmpty);
    });

    test('are dropped for another user after a restart', () async {
      await writeOffline();
      await reconnectWithExpiredToken();

      await start();
      await signIn(2);
      expect(NimvelloOffline.queue.pending, isEmpty);
      await start();
      expect(NimvelloOffline.queue.pending, isEmpty);
      expect(server.writes, isEmpty);
    });

    test('are kept when the token expired while the app was closed', () async {
      await writeOffline();
      server.validToken = null;
      await start();
      await pumpEventQueue();
      expect(NimvelloOffline.queue.pending, hasLength(1));

      // Ends the session, unless the replay already did.
      await expectLater(
        Nimvello.api.get<Object?>('/me'),
        throwsA(isA<ApiException>()),
      );
      await pumpEventQueue();
      expect(Nimvello.auth.check, isFalse);
      expect(NimvelloOffline.queue.pending, hasLength(1));

      await signIn(1);
      expect(server.writes.single.$1, 1);
    });

    test('that the server always refuses end one more session', () async {
      server.writeStatus = 401;
      await writeOffline();
      source.setOnline(true);
      await pumpEventQueue();
      expect(Nimvello.auth.check, isFalse);
      expect(NimvelloOffline.queue.pending, hasLength(1));

      await signIn(1);
      expect(Nimvello.auth.check, isFalse);
      expect(NimvelloOffline.queue.pending, isEmpty);

      await signIn(1);
      expect(Nimvello.auth.check, isTrue);
    });

    test('survive a second expiry when the server was down between', () async {
      await writeOffline();
      await reconnectWithExpiredToken();
      server.writeStatus = 500;
      await signIn(1);
      expect(NimvelloOffline.queue.pending, hasLength(1));

      source.setOnline(false);
      server.writeStatus = null;
      await reconnectWithExpiredToken();
      expect(NimvelloOffline.queue.pending, hasLength(1));
      await signIn(1);
      expect(server.writes.single.$1, 1);
    });

    test('are kept when the app changes the user meanwhile', () async {
      await writeOffline();
      server.writeStatus = 500;
      source.setOnline(true);
      await pumpEventQueue();
      expect(NimvelloOffline.queue.pending, hasLength(1));

      server.validToken = null;
      Nimvello.auth.currentUser.value = const AuthUser(id: 1, name: 'New');
      await pumpEventQueue();
      await NimvelloOffline.queue.flush();
      await pumpEventQueue();
      expect(Nimvello.auth.check, isFalse);
      expect(NimvelloOffline.queue.pending, hasLength(1));
    });

    test('include what a closing page still saves', () async {
      await writeOffline();
      await reconnectWithExpiredToken();
      await NimvelloOffline.queue.enqueue(
        OfflineRequest(
          id: 'late',
          method: 'POST',
          path: '/notes',
          data: {'title': 'Late'},
          createdAt: DateTime(2026, 1, 1),
        ),
      );
      await NimvelloOffline.queue.flush();
      expect(NimvelloOffline.queue.pending.last.userId, '1');

      await signIn(2);
      expect(NimvelloOffline.queue.pending, isEmpty);
      expect(server.writes, isEmpty);
    });

    test('outlive a session that ends before the id is known', () async {
      await writeOffline();
      await reconnectWithExpiredToken();
      server.loginHasId = false;
      await signIn(1);
      server.validToken = null;
      await expectLater(Nimvello.auth.me(), throwsA(isA<ApiException>()));
      await pumpEventQueue();
      expect(Nimvello.auth.check, isFalse);
      expect(NimvelloOffline.queue.pending, hasLength(1));

      await signIn(1);
      await Nimvello.auth.me();
      await pumpEventQueue();
      expect(server.writes.single.$1, 1);
    });

    test('wait until the id of the user is known', () async {
      server.loginHasId = false;
      await writeOffline();
      await Nimvello.auth.me();
      await reconnectWithExpiredToken();
      expect(NimvelloOffline.queue.pending.single.userId, '1');

      await signIn(1);
      expect(server.writes, isEmpty);
      await Nimvello.auth.me();
      await pumpEventQueue();
      expect(server.writes.single.$1, 1);

      source.setOnline(false);
      server.reachable = false;
      await expectLater(
        Nimvello.api.post<Object?>('/notes', data: {'title': 'Tea'}),
        throwsA(isA<ApiException>()),
      );
      await pumpEventQueue();
      server.reachable = true;
      await reconnectWithExpiredToken();
      await signIn(2);
      await Nimvello.auth.me();
      await pumpEventQueue();
      expect(NimvelloOffline.queue.pending, isEmpty);
      expect(server.writes, hasLength(1));
    });

    test('are cleared when nothing identifies the user', () async {
      await writeOffline(user: null);
      await reconnectWithExpiredToken();
      expect(NimvelloOffline.queue.pending, isEmpty);

      // Neither does a write that a closing page still makes stay.
      await NimvelloOffline.queue.enqueue(
        OfflineRequest(
          id: 'late',
          method: 'POST',
          path: '/notes',
          createdAt: DateTime(2026, 1, 1),
        ),
      );
      expect(NimvelloOffline.queue.pending, isEmpty);
    });

    test('are cleared by a logout that the user asked for', () async {
      await writeOffline();
      await Nimvello.logout();
      expect(NimvelloOffline.queue.pending, isEmpty);
    });

    test('of an earlier version belong to the restored user', () async {
      await writeOffline();
      final stored = storage.getJson('velora.offline.queue')!;
      final item = Map<String, dynamic>.from((stored['items'] as List).single);
      await storage.setJson('velora.offline.queue', {
        'items': [item..remove('userId')],
      });

      await start(online: false);
      expect(NimvelloOffline.queue.pending.single.userId, '1');
      final migrated = storage.getJson('velora.offline.queue')!;
      expect((migrated['items'] as List).single, containsPair('userId', '1'));
    });
  });

  group('NimvelloOfflinePlugin', () {
    test(
      'registers services, adds the interceptor, and flushes on reconnect',
      () async {
        SharedPreferences.setMockInitialValues({});
        final storage = await StorageService().init();
        final receivedPaths = <String>[];
        final api = await _apiService((options) {
          receivedPaths.add(options.path);
          return _jsonResponse(200, {'success': true});
        });
        final lifecycle = LifecycleRegistry();

        Get.put<NimvelloStorage>(storage);
        Get.put<ApiClient>(api);
        Get.put<ApiHttpClient>(api);
        Get.put<LifecycleRegistry>(lifecycle);

        const config = NimvelloConfig(
          appName: 'Test',
          apiBaseUrl: 'https://example.test',
        );
        final context = NimvelloContext(config);
        final source = ToggleConnectivitySource(online: false);
        final plugin = NimvelloOfflinePlugin(source: source);

        await plugin.register(context);
        // The platform is only asked after the first frame.
        expect(NimvelloOffline.isOnline, isTrue);
        await plugin.afterFirstFrame(context);

        expect(NimvelloOffline.connectivity, isA<ConnectivityService>());
        expect(NimvelloOffline.queue, isA<OfflineRequestQueue>());
        expect(NimvelloOffline.isOnline, isFalse);
        expect(api.dio.interceptors, contains(isA<OfflineQueueInterceptor>()));

        await NimvelloOffline.queue.enqueue(
          OfflineRequest(
            id: '1',
            method: 'POST',
            path: '/notes',
            data: {'title': 'queued'},
            createdAt: DateTime(2026, 1, 1),
          ),
        );

        source.setOnline(true);
        // Allow the fire-and-forget flush triggered by onOnline to complete.
        await pumpEventQueue();

        expect(receivedPaths, ['/notes']);
        expect(NimvelloOffline.queue.pending, isEmpty);
        expect(NimvelloOffline.isOnline, isTrue);

        // Enqueue a fresh item so beforeLogout()'s clear() is actually
        // exercised, rather than operating on an already-empty queue.
        await NimvelloOffline.queue.enqueue(
          OfflineRequest(
            id: '2',
            method: 'POST',
            path: '/notes',
            data: {'title': 'queued before logout'},
            createdAt: DateTime(2026, 1, 1),
          ),
        );
        expect(NimvelloOffline.queue.pending, isNotEmpty);

        await lifecycle.cleanup().beforeLogout();
        expect(NimvelloOffline.queue.pending, isEmpty);
      },
    );

    test('replays a persisted queue on startup when already online, '
        'without any connectivity event', () async {
      SharedPreferences.setMockInitialValues({});
      final storage = await StorageService().init();
      final receivedPaths = <String>[];
      final api = await _apiService((options) {
        receivedPaths.add(options.path);
        return _jsonResponse(200, {'success': true});
      });

      // Simulate a previous session that queued a write and was closed
      // before it could flush: persist an item directly via the queue,
      // then let the plugin's own queue (created in register()) load it
      // back from the same underlying storage.
      final seedQueue = await OfflineRequestQueue(
        storage: storage,
        api: api,
      ).load();
      await seedQueue.enqueue(
        OfflineRequest(
          id: '1',
          method: 'POST',
          path: '/notes',
          data: {'title': 'queued before restart'},
          createdAt: DateTime(2026, 1, 1),
        ),
      );

      final lifecycle = LifecycleRegistry();
      Get.put<NimvelloStorage>(storage);
      Get.put<ApiClient>(api);
      Get.put<ApiHttpClient>(api);
      Get.put<LifecycleRegistry>(lifecycle);

      const config = NimvelloConfig(
        appName: 'Test',
        apiBaseUrl: 'https://example.test',
      );
      final context = NimvelloContext(config);
      // Already online at startup -- no connectivity transition ever fires.
      final source = ToggleConnectivitySource(online: true);
      final plugin = NimvelloOfflinePlugin(source: source);

      await plugin.register(context);
      await pumpEventQueue();
      expect(receivedPaths, isEmpty, reason: 'not before the first frame');

      await plugin.afterFirstFrame(context);
      // The startup flush is fire-and-forget; let it run.
      await pumpEventQueue();

      expect(receivedPaths, ['/notes']);
      expect(NimvelloOffline.queue.pending, isEmpty);
    });

    test('replays a persisted queue when the first look fails', () async {
      SharedPreferences.setMockInitialValues({});
      final storage = await StorageService().init();
      final receivedPaths = <String>[];
      final api = await _apiService((options) {
        receivedPaths.add(options.path);
        return _jsonResponse(200, {'success': true});
      });
      final seedQueue = await OfflineRequestQueue(
        storage: storage,
        api: api,
      ).load();
      await seedQueue.enqueue(
        OfflineRequest(
          id: '1',
          method: 'POST',
          path: '/notes',
          data: {'title': 'queued before restart'},
          createdAt: DateTime(2026, 1, 1),
        ),
      );
      Get.put<NimvelloStorage>(storage);
      Get.put<ApiClient>(api);
      Get.put<ApiHttpClient>(api);
      Get.put<LifecycleRegistry>(LifecycleRegistry());
      final context = NimvelloContext(
        const NimvelloConfig(
          appName: 'Test',
          apiBaseUrl: 'https://example.test',
        ),
      );
      final plugin = NimvelloOfflinePlugin(source: _FailingSource());

      await plugin.register(context);
      // The failure is still reported, so that startup logs it.
      await expectLater(plugin.afterFirstFrame(context), throwsStateError);
      await pumpEventQueue();

      expect(receivedPaths, ['/notes']);
    });
  });
}

class _FailingSource extends ToggleConnectivitySource {
  @override
  Future<bool> isConnected() async => throw StateError('No platform.');
}

/// A Laravel-like API with one token per login. Users sign in with their id.
class _Server extends NimvelloPlugin implements HttpClientAdapter {
  bool reachable = true;

  /// The answer to every write, whatever its token is.
  int? writeStatus;

  /// Whether the login answer names the user's id. `/auth/me` always does.
  bool loginHasId = true;
  Object? validToken;
  int _logins = 0;

  /// The writes that arrived, with the user who sent them.
  final writes = <(Object? user, Object? data)>[];
  final _users = <Object?, Object?>{};

  @override
  String get name => 'server';

  @override
  Future<void> register(NimvelloContext context) async {
    context.find<ApiHttpClient>().dio.httpClientAdapter = this;
  }

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (!reachable) {
      throw DioException(
        requestOptions: options,
        type: DioExceptionType.connectionError,
      );
    }
    final data = options.data;
    if (options.path == '/auth/login') {
      final token = 'token-${++_logins}';
      final id = (data as Map)['id'];
      _users['Bearer $token'] = id;
      validToken = 'Bearer $token';
      return _jsonResponse(200, {
        'data': {
          'token': token,
          'user': {if (loginHasId) 'id': id, 'name': 'User $id'},
        },
      });
    }
    final token = options.headers['Authorization'];
    if (token == null || token != validToken) {
      return _jsonResponse(401, {'message': 'Unauthenticated.'});
    }
    if (options.path == '/auth/me') {
      return _jsonResponse(200, {
        'data': {
          'user': {'id': _users[token], 'name': 'User ${_users[token]}'},
        },
      });
    }
    final isWrite = options.path == '/notes';
    if (isWrite && writeStatus != null) {
      return _jsonResponse(writeStatus!, {'message': 'No.'});
    }
    if (isWrite) writes.add((_users[token], data));
    return _jsonResponse(200, {'data': null});
  }

  @override
  void close({bool force = false}) {}
}

/// An [ErrorInterceptorHandler] that swallows `next()` instead of completing
/// its internal completer. Calling `onError` directly (outside a real Dio
/// request pipeline) with the real handler leaves that completer's future
/// un-awaited, which surfaces as an unhandled async error in the test zone;
/// this fake sidesteps that since these tests only care about queue side
/// effects, not the propagated error.
class _NoopErrorHandler extends ErrorInterceptorHandler {
  @override
  void next(DioException error) {}
}

Future<NimvelloApiService> _apiService(
  FutureOr<ResponseBody> Function(RequestOptions options) handler,
) async {
  SharedPreferences.setMockInitialValues({});
  final storage = await StorageService().init();
  final api = NimvelloApiService(
    config: const NimvelloConfig(
      appName: 'Test',
      apiBaseUrl: 'https://example.test',
    ),
    storage: storage,
  );
  api.dio.httpClientAdapter = _FakeAdapter(handler);
  return api;
}

ResponseBody _jsonResponse(int statusCode, Object? body) {
  return ResponseBody.fromString(
    jsonEncode(body),
    statusCode,
    headers: {
      Headers.contentTypeHeader: ['application/json'],
    },
  );
}

class _FakeAdapter implements HttpClientAdapter {
  final FutureOr<ResponseBody> Function(RequestOptions options) handler;

  _FakeAdapter(this.handler);

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    return handler(options);
  }

  @override
  void close({bool force = false}) {}
}
