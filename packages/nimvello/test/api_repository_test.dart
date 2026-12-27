import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello/nimvello.dart';

class Post {
  const Post(this.id, this.name);

  Post.fromJson(Map<String, dynamic> json)
    : this(json['id'] as int?, json['name'] as String?);

  final int? id;
  final String? name;
}

// Compiles only while the client is not part of the class's interface.
class StubPosts implements ApiRepository<Post, int> {
  @override
  String get endpoint => '/posts';

  @override
  Post Function(Map<String, dynamic>) get fromJson => Post.fromJson;

  @override
  Future<List<Post>> index() async => [];

  @override
  Post parse(Object? value) => throw UnimplementedError();

  @override
  Future<Post> show(int id) => throw UnimplementedError();

  @override
  Future<Post> store(Map<String, dynamic> data) => throw UnimplementedError();

  @override
  Future<Post> update(int id, Map<String, dynamic> data) =>
      throw UnimplementedError();

  @override
  Future<void> destroy(int id) async {}
}

class PostsRepository extends ApiRepository<Post, int> {
  const PostsRepository() : super('/posts', Post.fromJson);

  Future<Post> publish(int id) async {
    final response = await Nimvello.api.post<Post>(
      '$endpoint/$id/publish',
      parser: parse,
    );
    return response.data!;
  }
}

class Backend implements HttpClientAdapter {
  final requests = <(String, String, Object?)>[];
  Object? reply;
  int status = 200;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add((options.method, options.path, options.data));
    return ResponseBody.fromString(
      jsonEncode(reply),
      status,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  test('a class can implement ApiRepository', () async {
    expect(await StubPosts().index(), isEmpty);
  });

  const repository = PostsRepository();
  late Backend backend;

  setUp(() async {
    await Nimvello.testBoot();
    backend = Backend();
    (Nimvello.api as NimvelloApiService).dio.httpClientAdapter = backend;
  });
  tearDown(Nimvello.reset);

  test('index reads a plain, a wrapped and a paginated list', () async {
    const records = [
      {'id': 1, 'name': 'One'},
      {'id': 2, 'name': 'Two'},
    ];
    for (final reply in [
      records,
      {'data': records},
      {
        'success': true,
        'data': {'data': records, 'total': 2},
      },
    ]) {
      backend.reply = reply;
      final posts = await repository.index();
      expect(posts.map((post) => post.name), ['One', 'Two'], reason: '$reply');
    }
    expect(backend.requests.toSet(), {('GET', '/posts', null)});

    backend.reply = {'data': null};
    expect(await repository.index(), isEmpty);
  });

  test('show, store and update send the request and read the record', () async {
    for (final reply in [
      {'id': 7, 'name': 'Seven'},
      {
        'data': {'id': 7, 'name': 'Seven'},
      },
    ]) {
      backend.reply = reply;
      for (final post in [
        await repository.show(7),
        await repository.store({'name': 'new'}),
        await repository.update(7, {'name': 'changed'}),
      ]) {
        expect((post.id, post.name), (7, 'Seven'), reason: '$reply');
      }
    }
    final sent = backend.requests.map((request) => (request.$1, request.$2));
    expect(sent.take(3), [
      ('GET', '/posts/7'),
      ('POST', '/posts'),
      ('PUT', '/posts/7'),
    ]);
    expect(backend.requests[1].$3, {'name': 'new'});
    expect(backend.requests[2].$3, {'name': 'changed'});
  });

  test('ids can be text', () async {
    backend.reply = {'id': null, 'name': 'Seven'};
    const id = '01hq-7f';
    const byText = ApiRepository<Post, String>('/posts', Post.fromJson);
    await byText.show(id);
    await byText.update(id, {'name': 'changed'});
    await byText.destroy(id);
    expect(backend.requests.map((request) => request.$2).toSet(), {
      '/posts/$id',
    });
  });

  test('a reply without a record is an error, not an empty model', () async {
    for (final reply in [
      null,
      'OK',
      [1],
      {'data': null},
    ]) {
      backend.reply = reply;
      await expectLater(
        repository.show(7),
        throwsA(isA<ApiException>()),
        reason: '$reply',
      );
    }
  });

  test('ids are encoded into the path', () async {
    backend.reply = {'id': null, 'name': 'Seven'};
    const byText = ApiRepository<Post, String>('/posts', Post.fromJson);
    const id = 'a b/../c?d#e';
    await byText.show(id);
    await byText.update(id, {});
    await byText.destroy(id);
    expect(backend.requests.map((request) => request.$2).toSet(), {
      '/posts/a%20b%2F..%2Fc%3Fd%23e',
    });
  });

  test('destroy deletes the record and accepts an empty reply', () async {
    await repository.destroy(7);
    expect(backend.requests, [('DELETE', '/posts/7', null)]);
  });

  test('a method added by a subclass reads its reply with parse', () async {
    backend.reply = {
      'data': {'id': 7, 'name': 'Seven'},
    };
    expect((await repository.publish(7)).name, 'Seven');
    expect(backend.requests.single.$2, '/posts/7/publish');
  });

  test('a refused request throws the validation errors', () async {
    backend
      ..status = 422
      ..reply = {
        'message': 'Invalid.',
        'errors': {
          'name': ['Name is taken.'],
        },
      };
    await expectLater(
      repository.store({'name': 'One'}),
      throwsA(
        isA<ApiException>().having((error) => error.errors['name'], 'name', [
          'Name is taken.',
        ]),
      ),
    );
  });
}
