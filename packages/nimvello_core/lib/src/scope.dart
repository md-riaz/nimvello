import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:get/get.dart';

/// What one boot registers. Registrations stay here, out of GetX, until
/// [publish], and [dispose] takes all of them back.
///
/// `Nimvello.boot()` creates one. A plugin uses it through its
/// `NimvelloContext`.
final class NimvelloScope {
  final Map<Type, _Registration<Object?>> _staged = {};
  final List<FutureOr<void> Function()> _disposers = [];
  final List<FutureOr<void> Function()> _stops = [];
  bool _published = false;
  Future<void>? _disposing;

  bool get isDisposed => _disposing != null;

  /// The registration of [T] here, else the one in GetX.
  T find<T>() {
    final staged = _published ? null : _staged[T];
    return staged == null ? Get.find<T>() : staged.value as T;
  }

  bool isRegistered<T>() =>
      (!_published && _staged.containsKey(T)) || Get.isRegistered<T>();

  /// Registers [dependency] as a permanent singleton. The first registration of
  /// a type wins. A `GetxService` gets its `onInit` now, and its `onClose` when
  /// the scope is disposed.
  void put<T>(T dependency) {
    _add<T>(_Registration<T>(() => dependency));
    if (!_published) _staged[T]!.value;
  }

  /// Registers a singleton that [builder] creates when it is first resolved.
  void lazyPut<T>(T Function() builder) => _add<T>(_Registration<T>(builder));

  /// Runs [disposer] when the scope is disposed, before the disposers that were
  /// added earlier. In a disposed scope it runs at once, and this throws.
  void onDispose(FutureOr<void> Function() disposer) {
    if (isDisposed) {
      unawaited(_run(disposer));
      throw _disposedError();
    }
    _disposers.add(disposer);
  }

  /// Runs [stop] as soon as [dispose] is called, before it returns, to end
  /// work that must not go on or that uses what a disposer closes. No disposer
  /// runs until the future that [stop] returns completes. In a disposed scope
  /// it runs at once, and this throws.
  void onStop(FutureOr<void> Function() stop) {
    if (isDisposed) {
      unawaited(_run(stop));
      throw _disposedError();
    }
    _stops.add(stop);
  }

  /// Puts the registrations in GetX, in the order they were made. They replace
  /// what GetX already holds of the same types. Later registrations go to GetX
  /// at once.
  void publish() {
    if (isDisposed) throw _disposedError();
    _published = true;
    for (final registration in _staged.values) {
      registration.publish();
    }
  }

  /// Calls every [onStop] function and waits for them, then runs the disposers
  /// and removes the registrations, in the reverse order of their creation. An
  /// error is reported to `FlutterError.onError` and does not
  /// stop the rest. Calling it again returns the same future.
  Future<void> dispose() {
    if (_disposing case final disposing?) return disposing;
    final stopped = Completer<Object?>();
    final disposing = _disposing = _dispose(stopped.future);
    stopped.complete(Future.wait([for (final stop in _stops) _run(stop)]));
    _stops.clear();
    return disposing;
  }

  void _add<T>(_Registration<T> registration) {
    if (isDisposed) throw _disposedError();
    // As in GetX: the registration that is there stays.
    if (_published ? Get.isRegistered<T>() : _staged.containsKey(T)) return;
    if (_published) {
      registration.publish();
    } else {
      _staged[T] = registration;
    }
    _disposers.add(() => registration.remove(published: _published));
  }

  Future<void> _dispose(Future<Object?> stopped) async {
    await stopped;
    for (final disposer in _disposers.reversed.toList()) {
      await _run(disposer);
    }
    _disposers.clear();
    _staged.clear();
  }

  static Future<void> _run(FutureOr<void> Function() disposer) async {
    try {
      await disposer();
    } catch (error, stackTrace) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stackTrace,
          library: 'nimvello',
          context: ErrorDescription('while disposing'),
        ),
      );
    }
  }

  static StateError _disposedError() =>
      StateError('This boot was disposed, for example by Nimvello.reset().');
}

class _Registration<T> {
  _Registration(this._builder);

  final T Function() _builder;
  T? _value;
  bool _built = false;

  T get value {
    if (!_built) {
      final value = _value = _builder();
      _built = true;
      // GetX does this on its first resolve; a staged service needs it too.
      if (value is GetLifeCycleBase) value.onStart();
    }
    return _value as T;
  }

  void publish() {
    if (Get.isRegistered<T>()) {
      Get.delete<T>(force: true);
      // A lazy builder with `fenix` survives a delete: let ours replace it.
      if (Get.isRegistered<T>()) GetInstance().markAsDirty<T>();
    }
    if (_built) {
      Get.put<T>(value, permanent: true);
    } else {
      // Permanent, so that only `dispose` removes it.
      GetInstance().lazyPut<T>(() => value, permanent: true);
    }
  }

  void remove({required bool published}) {
    if (published) {
      // Twice, when it replaced an earlier builder.
      for (var i = 0; i < 2 && Get.isRegistered<T>(); i++) {
        Get.delete<T>(force: true);
      }
    } else if (_built) {
      final value = _value;
      if (value is GetLifeCycleBase) value.onDelete();
    }
  }
}
