# Design: outbox (WP 4.2)

Status: approved by the owner on 2027-01-01, including the two recommendations at the end. Not implemented.

## Problem

Queued writes live in one JSON value in preferences (`velora.offline.queue`), apart from the local rows they change.

| Gap | Cause |
|---|---|
| Process death between the local write and the enqueue leaves a row that is never sent | Two stores, no shared transaction. The undo code in `OfflineFirstRepository` only covers thrown errors |
| A refused write disappears | The queue drops it and calls `onRejected`; nothing is kept |
| HTTP, queue and interceptor coordinate through `options.extra` flags | Three components can send or capture the same write: `RetryInterceptor`, `OfflineQueueInterceptor`, the queue |
| Owner of a write is guessed (`''`, `ownerUnknown`, `_expiredUserId`) | The queue does not know the session |

## Model

The outbox is a table in the app's `AppDatabase`, owned by `nimvello_offline`.

```text
nimvello_outbox(
  id TEXT PRIMARY KEY,   -- UUID, also the Idempotency-Key
  seq INTEGER,           -- send order
  owner TEXT NULL,       -- user id; NULL for a guest
  record TEXT NULL,      -- "<table>/<primary key>", for ordering and pull()
  method TEXT, path TEXT, body TEXT, user_scoped INTEGER,
  state TEXT,            -- pending | failed
  failure TEXT NULL,     -- status, message and field errors of a refusal
  created_at INTEGER
)
```

```dart
await outbox.commit(
  local: () => notes.upsert(data),      // same transaction
  op: OutboxOp.post('/notes', body: data, record: notes.record(id)),
);

Stream<List<OutboxEntry>> outbox.watch({OutboxState? state});
Future<void> outbox.retry(String id);
Future<void> outbox.discard(String id);
```

`local` and the insert commit together or not at all. With a session, the transaction runs inside `SessionHandle.commit`, so a closed session cannot add a write.

`OfflineFirstRepository.store/update/destroy` keep their signatures and become one `commit` each. The hand-written undo code is removed.

## Sending

One flush at a time, oldest `seq` first, only rows of the signed-in owner (or guest rows).

| Answer | Row |
|---|---|
| 2xx, `success` not false | deleted |
| no connection, timeout, 408, 429, 5xx | stays `pending`; retry with doubling delay |
| 401 | stays `pending`; flush stops; the session of WP 4.1 ends or takes over a newer token |
| other 4xx, or 2xx with `success: false` | `failed`, kept until `retry` or `discard` |

- A `failed` row holds back later rows with the same `record`. Other records continue.
- `pull()` does not overwrite a record that has any row, pending or failed. `discard` deletes the row only; the next `pull()` restores the server's version.
- A 401 answering the first write after a sign-in marks it `failed`, so it cannot end every new session.
- Delivery is at least once. A server that ignores `Idempotency-Key` can apply a write twice.

## HTTP

`RetryInterceptor` retries `GET`, `HEAD` and `OPTIONS` only. `retryKey`, `autoKeyExtra`, `retryNonIdempotent`, `OfflineQueueInterceptor`, `ReplayStamp` and the replay extras are removed.

## Logout

| Case | Rows of that owner |
|---|---|
| `logout()` or server end that is not an expiry | deleted by the cleanup hook (safe to run twice) |
| session expired | kept for that owner's next login |
| another user signs in | deleted before their session opens |

## Migration

On first start, each item of `velora.offline.queue` is inserted in one transaction, then the key is deleted. Running it again inserts nothing new (the id is the old idempotency key). An item with no recorded owner goes to the data owner of the session record, else it is a guest's.

## Breaking changes

- `nimvello_offline` requires `nimvello_db`, on web too (SQLite WASM assets).
- A plain `api.post` made offline is no longer queued. It fails with `NetworkFailure`; queued writes go through `outbox.commit` or `OfflineFirstRepository`.
- Writes are no longer retried inside one request.
- `OfflineRequestQueue`, `OfflineRequest`, `onRejected`, `excludedPaths`, `shouldQueue`, `unscopedPathsToQueue` are removed.
- `commit` while signed in as a user without an id throws.

## Proof

Behaviour tests over an in-memory database and `FakeApiClient`: a failing `local` leaves no row and a failing insert leaves no local change; a new outbox over the same database resends with the same id; order per record; a refused row stays visible; no row is sent under another user; the migration run twice.

Not covered: two processes or isolates flushing at once.

## Decisions for the owner

| # | Question | Recommendation | Cost |
|---|---|---|---|
| 1 | Stop queueing plain `api.post` calls? | Yes. A captured request has no local change to commit with | Apps relying on it must move those calls to `outbox.commit` |
| 2 | Does a refused write block the whole owner queue? | No, only later writes to the same record. This is FIFO per record, looser than the spec's FIFO per owner | A write depending on a refused write to another record is sent and may be refused too |
