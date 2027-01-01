import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello/nimvello.dart';

void main() {
  setUp(Nimvello.testBoot);
  tearDown(Nimvello.reset);

  group('NimvelloPaginatedController', () {
    late _Pages controller;

    setUp(() => controller = _Pages()..onInit());

    test('a reload during loadMore replaces what that load brings', () async {
      controller.answer(0, ['a'], page: 1);
      await pumpEventQueue();

      final more = controller.loadMore();
      final reload = controller.reload();
      expect(controller.asked, [1, 2, 1]);

      controller.answer(1, ['old'], page: 2);
      await more;
      expect(controller.items, isEmpty);
      expect(controller.loading.value, isTrue);

      controller.answer(2, ['new'], page: 1);
      await reload;
      expect(controller.items, ['new']);
      expect(controller.loading.value, isFalse);
      expect(controller.isRefreshing.value, isFalse);
      expect(controller.currentPage, 2);
    });

    test('a failure of a replaced load is not shown', () async {
      controller.answer(0, ['a'], page: 1);
      await pumpEventQueue();

      final more = controller.loadMore();
      final reload = controller.reload();
      controller.pending[1].completeError(StateError('old'));
      await more;
      controller.answer(2, ['new'], page: 1);
      await reload;

      expect(controller.failure, isNull);
      expect(controller.items, ['new']);
    });

    test('a failed page keeps the items beside a run that succeeds', () async {
      controller.answer(0, ['a'], page: 1);
      await pumpEventQueue();

      final more = controller.loadMore();
      final other = Completer<void>();
      final running = controller.run(() => other.future);
      controller.pending[1].completeError(StateError('page'));
      await more;
      expect(controller.loading.value, isTrue);
      other.complete();
      await running;

      expect(controller.failure, isA<UnexpectedFailure>());
      expect(controller.items, ['a']);
      expect(controller.loading.value, isFalse);
    });

    test('another run() does not let a page load twice', () async {
      controller.answer(0, ['a'], page: 1);
      await pumpEventQueue();

      final more = controller.loadMore();
      await controller.run(() async {});
      final again = controller.loadMore();
      expect(controller.asked, [1, 2]);

      controller.answer(1, ['b'], page: 2);
      await Future.wait([more, again]);
      expect(controller.items, ['a', 'b']);
    });
  });

  group('NimvelloCursorController', () {
    late _Cursors controller;

    setUp(() => controller = _Cursors()..onInit());

    test('a reload during loadMore starts from the beginning', () async {
      controller.answer(0, ['a'], next: 'two');
      await pumpEventQueue();

      final more = controller.loadMore();
      final reload = controller.reload();
      expect(controller.asked, [null, 'two', null]);

      controller.answer(2, ['new'], next: 'second');
      await reload;
      controller.answer(1, ['old'], next: 'stale');
      await more;
      expect(controller.items, ['new']);

      controller.loadMore();
      expect(controller.asked.last, 'second');
    });

    test('another run() does not let a page load twice', () async {
      controller.answer(0, ['a'], next: 'two');
      await pumpEventQueue();

      controller.loadMore();
      await controller.run(() async {});
      controller.loadMore();

      expect(controller.asked, [null, 'two']);
    });
  });
}

class _Pages extends NimvelloPaginatedController<String> {
  final asked = <int>[];
  final pending = <Completer<PaginatedData<String>>>[];

  @override
  Future<PaginatedData<String>> fetchPage(int page) {
    asked.add(page);
    pending.add(Completer());
    return pending.last.future;
  }

  void answer(int request, List<String> data, {required int page}) =>
      pending[request].complete(
        PaginatedData(
          data: data,
          currentPage: page,
          lastPage: 3,
          perPage: 1,
          total: 3,
        ),
      );
}

class _Cursors extends NimvelloCursorController<String, String> {
  final asked = <String?>[];
  final pending = <Completer<CursorPage<String, String>>>[];

  @override
  Future<CursorPage<String, String>> fetchNextPage(String? cursor) {
    asked.add(cursor);
    pending.add(Completer());
    return pending.last.future;
  }

  void answer(int request, List<String> data, {String? next}) =>
      pending[request].complete(CursorPage(data: data, nextCursor: next));
}
