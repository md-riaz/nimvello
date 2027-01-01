# Design: outbox (WP 4.2)

Status: implemented. Approved by the owner on 2027-01-01, including the two recommendations at the end.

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
Future<List<OutboxEntry>> outbox.discardWhere(bool Function(OutboxOp op) test);
bool outbox.markReported(String id);

Stream<Map<String, OutboxEntry>> repository.watchRefused(); // by record id
Future<void> repository.discard(ID id);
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
- A refused write is never discarded by itself, as that would lose the input of a refused create. `repository.discard` deletes all rows of the record in one statement, so a held write is not sent against a record that was never created, removes the local row if the create was among them, and pulls.
- `markReported` answers once per refusal of an app run, and again after `retry`.
- A write without a `record`, as migrated ones, belongs to the record that its path or body names, for `watchRefused` and `discard` as for `pull()`.
- A driver can give a session to another user. `commit` then throws instead of storing the write for either, and a write that was chosen for the user before is not sent: `ApiHttpClient.sendIfExtra` asks when the token is read, and `AuthService` takes another user over together with their token. The token-time check needs `ApiHttpClient`: a custom `ApiClient` reads its token where the framework cannot see, so it is only covered while the write is being chosen. Such a driver and client together must not change the user of a session in place.
- A 401 that ends the session, answering the first write of the sending that follows an online sign-in, marks it `failed`, so it cannot end every new session.
- A 401 that did not end the session because its token was replaced meanwhile is tried once more at once.
- A 401 for a `userScoped: false` write marks it `failed`: no session token can change the answer.
- A receive timeout of the `ApiHttpClient` that is shorter than 2 minutes is raised to that for a write, so that a slow server is not sent it again and again. A longer or disabled one stays.
- The `Idempotency-Key` header is added only when the client is an `ApiHttpClient`, because `ApiClient` takes no headers.
- `pull()` also leaves alone the records of writes without a `record` whose path names them, which is what migrated writes are.
- The owner of a write is fixed when `commit` is called. After the server ended a session (expired or rejected), and until the next login, a write with `userScoped: true` belongs to that user, so that a page that saves while it closes does not make a guest's row. When that user is unknown, as after a restart before the cleanup finished, such a `commit` throws `OutboxClosedException`; `userScoped: false` still writes a guest's row. After `logout()` it is a guest's: the outbox cannot tell a late save from a write of the signed-out app, so pages must stop saving before they log out.
- A `flush` asked for while one runs is served by another pass when the run halted and the session is another one by now.
- `pull()` takes the id from the first segment below the endpoint, so `POST {endpoint}/{id}/complete` without a `record` holds `{id}`.
- Delivery is at least once. A server that ignores `Idempotency-Key` can apply a write twice.

## HTTP

`RetryInterceptor` retries `GET`, `HEAD` and `OPTIONS` only. `retryKey`, `autoKeyExtra`, `retryNonIdempotent`, `OfflineQueueInterceptor`, `ReplayStamp` and the replay extras are removed. `TRACE` is no longer retried, and a request with a `FormData` or stream body never is, so the multipart copying is gone.

## Logout

| Case | Rows of that owner |
|---|---|
| `logout()` or server end that is not an expiry | deleted by the cleanup hook (safe to run twice) |
| session expired | kept for that owner's next login |
| another user signs in | deleted when their session opens; rows are read by owner, so none is shown or sent before |

## Migration

When the outbox is first used, the items of `velora.offline.queue` are inserted in one transaction, then the key is deleted. Running it again inserts nothing new (the id is the old idempotency key). Items that share a key were separate writes and stay so: the later ones get the key with `-2`, `-3`, and so on. An item with no recorded owner goes to the data owner of the session record, and without stored data it is a guest's. With stored data of an unknown user it is dropped, as it must not become a guest's.

## Breaking changes

- `nimvello_offline` requires `nimvello_db`, on web too (SQLite WASM assets).
- A plain `api.post` made offline is no longer queued. It throws an `ApiException` with `isConnectionError` (a `NetworkFailure` or, on a timeout, a `TimeoutFailure` as a failure); queued writes go through `outbox.commit` or `OfflineFirstRepository`.
- Writes are no longer retried inside one request, and neither is `TRACE` or a request with a multipart body.
- `OfflineRequestQueue`, `OfflineRequest`, `onRejected`, `excludedPaths`, `shouldQueue`, `unscopedPathsToQueue` are removed.
- `commit` while signed in as a user without an id throws.
- `HttpAuth.endpoints` is removed; only the queue's interceptor read it. The deprecated `AuthService.hasStoredUser` and `storedUserId` are replaced by `storedData`.

## Proof

Behaviour tests over an in-memory database and `FakeApiClient`: a failing `local` leaves no row and a failing insert leaves no local change; a new outbox over the same database resends with the same id; order per record; a refused row stays visible; no row is sent under another user; the migration run twice.

Not covered: two processes or isolates flushing at once.

## Decisions for the owner

| # | Question | Recommendation | Cost |
|---|---|---|---|
| 1 | Stop queueing plain `api.post` calls? | Yes. A captured request has no local change to commit with | Apps relying on it must move those calls to `outbox.commit` |
| 2 | Does a refused write block the whole owner queue? | No, only later writes to the same record. This is FIFO per record, looser than the spec's FIFO per owner | A write depending on a refused write to another record is sent and may be refused too |
