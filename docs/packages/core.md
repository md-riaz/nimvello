# nimvello_core

Shared plugin, configuration extension, logout lifecycle, and failure contracts for
Nimvello packages. The Nimvello umbrella re-exports these APIs and provides the
composed application configuration and HTTP interceptor integration.

Plugins implement `NimvelloPlugin` and register services through
`NimvelloContext`, which keeps them in the boot's `NimvelloScope` until every
plugin has registered ([plugins](../plugins.md#nimvellocontext-api)). A context
made without a scope, as in a plugin's own test, uses GetX directly. Logout participants implement `LogoutAware`, with a stable
`id`, and register with `LifecycleRegistry`. `LifecycleRegistry.cleanup()` runs
them once; its `finish()` answers a `CleanupResult`: `Clean`, or `Pending` with
the ids of the hooks that did not finish. See
[When a cleanup does not finish](../auth.md#when-a-cleanup-does-not-finish).

## Failures and results

`NimvelloFailure` is a sealed class that says why an operation failed. `NimvelloFailure.from(error, stackTrace)` turns anything thrown into exactly one case. `cause` is what was thrown and `stackTrace` is where, both for logs; neither belongs on screen.

| Failure | What maps to it |
|---|---|
| `NetworkFailure` | An `ApiException` with `isConnectionError` that is not a timeout |
| `TimeoutFailure` | An `ApiException` with `isTimeout` or status 408, and a `TimeoutException` |
| `UnauthorizedFailure` (`statusCode`) | An `ApiException` with `sessionEnded` or status 401 or 403, and an `AuthSessionEndedException` |
| `ValidationFailure` (`errors`) | An `ApiException` with status 422, or with field errors and no status of 500 or more |
| `ServerFailure` (`statusCode`) | An `ApiException` with any other status of 400 or more |
| `StorageUnavailableFailure` | A `SecureStorageException`, a `StorageException` that is not about a malformed value, and an `ApiException` caused by one of them |
| `UnexpectedFailure` | Everything else, including a `DioException` from a `Dio` of your own and an answer that could not be read |

The first row of the table that fits an `ApiException` wins, in this order: unauthorized, timeout, network, validation, server. An exception of your own implements `FailureSource` to be something other than unexpected.

`Result<T>` is a `Success<T>` with a `value` or a `Failed<T>` with a `failure`. `NimvelloController.run()` returns it; [architecture](../architecture.md#controllers-own-their-own-rx-state) says what a controller and the screen get from it.

## Measure startup

Pass a `BootTimer` to `Nimvello.boot()` to see where startup time goes. Without one, nothing is measured.

```dart
Future<void> main() async {
  final timer = BootTimer(observer: MyBootObserver());
  WidgetsFlutterBinding.ensureInitialized();
  await timer.measure('environment', NimvelloEnv.load);
  await Nimvello.boot(config: config, timer: timer);

  runApp(const MyApp());
  WidgetsBinding.instance.addPostFrameCallback(
    (_) => timer.mark('first_frame'),
  );
}
```

`Nimvello.bootReport` holds the finished `BootReport`, including after a boot that threw. It is `null` when no timer was passed. Each `BootMeasurement` in the report has a fixed `phase`, a `component` name, a `start` offset, a `duration`, an `outcome`, and an `errorCode` when it did not succeed. Times come from a monotonic clock, so a change to the system clock does not affect them.

| `BootPhase` | Component | Measured |
|---|---|---|
| `storage` | `storage` | Opening preferences and secure storage |
| `auth` | `auth` | Restoring the saved session |
| `plugin` | The plugin's name | Each plugin's `register` |
| `auth` | `resume` | Asking the auth driver to reconnect, after the first frame |
| `notifications` | `notifications` | Notification setup, after the first frame, when notifications are enabled |
| `plugin` | `after_first_frame`, with the plugin as `parent` | Each plugin's `afterFirstFrame` |
| `app` | `translations`, `app_task` | The other languages, and each of boot's `afterFirstFrame` tasks |
| `app` | Your own name | Steps you pass to `timer.measure` and milestones you pass to `timer.mark` |

The report covers `boot()` up to its return. The steps [after the first frame](../performance.md) arrive at the observer and in `timer.measurements`.

`outcome` is `success`, `failure`, `cancelled`, or `timeout`. A `TimeoutException` counts as a timeout, and a step that throws `BootCancelledException` counts as cancelled. The error itself is rethrown as usual.

A timed step costs a few microseconds: 8.3 µs with a timer and an observer, against 3.1 µs for the same call without a timer. That is one run of `test/boot_timer_benchmark_test.dart` in debug mode on a GitHub Ubuntu runner in December 2026, so read it as an order of magnitude.

A plugin can time a part of its own `register` with `context.measure('open_queue', openQueue)`. The step appears with the plugin's name as its `parent`.

A slow phase is where the time was spent, which is not always the cause. A database plugin that waits for a busy disk is slow for a reason outside the plugin.

### What a report can contain

A report has no configuration values, URLs, or exception messages, because errors are reduced to a `BootErrorCode`. Component names are the one free-form part, so keep them constant. A name with anything other than letters, digits, `_`, `-`, or `.`, or one longer than 64 characters, is reported as `unnamed`.

An observer that throws, or whose future fails, is ignored.

### Send a report to your monitoring

Nimvello sends nothing. Your app decides what to sample and where it goes. Every tracing SDK has some way to record a span with explicit start and end times, so put that call behind a small interface of your own and map the report onto it:

```dart
/// Implemented by your app with Sentry, OpenTelemetry, or a local log.
abstract interface class TraceSink {
  void span(
    String name, {
    required DateTime start,
    required DateTime end,
    required String status,
    String? parent,
  });
}

class BootTraceObserver extends BootObserver {
  const BootTraceObserver(this.sink);

  final TraceSink sink;

  @override
  void onComplete(BootReport report) {
    // Offsets are monotonic. Only the anchor uses the wall clock.
    final end = DateTime.now().toUtc();
    final start = end.subtract(report.duration);
    sink.span(
      'app.boot',
      start: start,
      end: end,
      status: report.errorCode?.name ?? 'ok',
    );
    for (final step in report.measurements) {
      sink.span(
        'boot.${step.phase.name}.${step.component}',
        parent: step.parent == null
            ? 'app.boot'
            : 'boot.${step.phase.name}.${step.parent}',
        start: start.add(step.start),
        end: start.add(step.start + step.duration),
        status: step.errorCode?.name ?? 'ok',
      );
    }
  }
}
```

`onComplete` runs before the first frame, so add `first_frame` from `onMeasurement` if you want it in the trace.
