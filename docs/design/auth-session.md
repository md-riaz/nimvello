# Design: auth session (WP 4.1)

Status: implemented. Approved by the owner on 2026-12-27, including the three recommendations at the end.

## Problem

`AuthService` (`packages/nimvello_auth/lib/src/auth_service.dart`, 815 lines) tracks one session with `_attempt`, `_logouts`, `_sessions`, `_opening`, `_openingSink`, `_pendingSink`, `_challengeSink`, `_runningLogout` and `_abandoned`. Each await is followed by a different combination of checks. Storage is spread over a token slot and two preference keys with no record of what was in progress. That causes the known gaps of PR #192:

| Gap | Cause |
|---|---|
| A failed token write on Apple can delete the previous token | One secret slot is overwritten in place |
| New user can see data a failed logout hook left | Cleanup has no result and is not recorded |
| Failed sign-in after replacement loses unsynced writes | Cleanup runs before the new session is safely stored |
| Failed teardown is not retried | The owner of the local data is removed with the user |
| Unrestorable user dropped without teardown; sign-in over a live session runs none | Each path clears by hand |

## Model

```dart
sealed class Session {}
final class SignedOut extends Session { final AuthEnd? reason; }
final class SignedIn  extends Session { final SessionHandle handle; }
final class Ending    extends Session { final SessionHandle? handle; final AuthEnd? reason; }

sealed class SignInAttempt {}
final class NoAttempt  extends SignInAttempt {}
final class Attempting extends SignInAttempt {}
final class Challenged extends SignInAttempt { final Object challenge; }

abstract interface class SessionHandle {
  String get id;              // random, never reused
  Authenticatable get user;
  String? get userId;
  bool get isOpen;
  /// Runs [write] only while this session is open. Ending waits for it.
  Future<bool> commit(Future<void> Function() write);
}
```

One `SessionMachine` owns `Session` and `SignInAttempt` and is the only writer of credentials and the session record. Apps read them.

**Transitions are serialized** through one queue: open, update, end, `commit`. Driver network calls and token reads for requests stay outside it. A `logout()` made from a logout hook is answered at once with `Pending`, also for the hooks of a sign-in or a boot retry: the run waits for the hook, so the call waits neither for the run nor behind it. The hooks run in a zone of their own, which tells such a call from one of the app.

| From | Event | To |
|---|---|---|
| SignedOut | driver accepts credentials | SignedIn |
| SignedIn | `signIn` | throws `AlreadySignedInException` |
| SignedIn | `logout`, driver `end`, rejected token | Ending |
| Ending | cleanup returns (clean or pending) | SignedOut |
| Ending | `signIn` | waits, then signs in |
| SignedOut | `logout` | Ending without a handle: the teardown still runs |
| any | `update` or `end` from a closed handle | ignored |

## Storage

One record in preferences, plus one secret per session revision.

```text
nimvello.auth.session = {
  phase: active | ending | none,
  sessionId, rev, secretKey, user, expiresAt,
  endReason,            // why the server ended a session that is ending
  hasLegacy,            // keys of an earlier version still to be deleted
  dataOwner,            // whose data is on this device; outlives the session
  hasData,              // tells data of a user without an id from none
  pendingCleanup: [hook ids],
  staleSecrets: [keys]  // still to be deleted
}
secure: nimvello.auth.secret.<sessionId>.<rev>.<random>
```

A secret is **never overwritten**. The random part keeps two writers of one revision apart. Open or refresh: write the new key, point the record at it, delete the old key. A failed or slow write leaves the previous secret untouched, on every platform. A late write lands on a key nothing points to.

Verified: `shared_preferences` on Linux and Windows (2.4.1) rewrites its JSON file in place, so a write there is not all-or-nothing. With `StorageService` on those two platforms the record is its own file, written as a temporary file and renamed over it. Elsewhere, and with another `NimvelloStorage`, it stays in the preferences.

A clean cleanup clears `dataOwner` and `hasData`.

**Other writers.** A background isolate has its own machine over the same stores. The record is read again before it is written; one that changed since is taken over, never written over. An update of a session that has ended is dropped. An unread record is never written. Hooks take long enough for the record to change, so it is read again before what a cleanup came to is recorded; when it is about another session by then, nothing is recorded, and a sign-in throws `AlreadySignedInException`.

A session that another one replaced is found out when it is ended (`logout()`, driver `end`, 401). `LogoutHandler.leave` then cancels the user's requests, signs out with the driver, opens the logout route and resets what the framework holds in memory. No hook that may delete stored data runs, neither logout hooks nor feature disposers, and the device token is kept: all of that is the other session's. An app's own app-wide caches react to `auth.session` becoming `SignedOut`.

Another writer is read with `SessionRecordStore.read`, which answers what is stored now. The preference store uses `NimvelloStorage.fetchString`, not `reload()`, which would take back writes of other preferences that are still under way. This is a check and then a write without a lock, so writes at the same moment can still collide.

### Opening a session

1. Driver returns a session. Nothing local has changed yet, so a failed sign-in discards nothing.
2. Write its secret under a new key.
3. If the data on the device is another user's, or a logout was interrupted, run cleanup. For another user it must report clean.
4. Write the record: `active`, `dataOwner` = new user.

A failure at 2 or 3 revokes the new session and throws. A failure at 2 leaves the previous user's data intact.

### Boot

| Record | Action |
|---|---|
| `none` | SignedOut |
| `ending` | Delete the secret, SignedOut with the stored reason. Pending cleanup runs (no navigation) in `start()`, once the hooks are registered |
| `active`, secret unreadable | SignedOut, record untouched (as today) |
| `active`, user unreadable or driver rejects | Delete the secret, keep `dataOwner`, SignedOut |
| `active`, restored | SignedIn |

## Cleanup

```dart
sealed class CleanupResult {}
final class Clean   extends CleanupResult {}
final class Pending extends CleanupResult { final List<String> hooks; }
```

- Hooks get a stable `id` and must be safe to run twice.
- A hook that throws or times out is pending. A timed-out hook that later succeeds is removed.
- Logout always deletes the credential and signs out, whatever cleanup reports.
- With pending cleanup, the same user can sign in. A different user triggers a retry; if it is still pending, sign-in throws `CleanupPendingException`.
- A retry runs every registered hook, not only the pending ones: the owner may have used the app since, and hooks are safe to run twice. A pending id without a registered hook stays pending. A `logout()` while signed out is a retry too.
- A pending cleanup is retried at boot only for a record left in `ending`.
- Two participants can't share an id; `register` throws.
- `clearSession` doesn't throw into the handler: a secret that can't be deleted does not make the hooks pending.
- `logout()` returns `Future<CleanupResult>`; existing `await logout()` calls keep compiling.

## Requests

`ApiHttpClient` takes a `RequestSession? Function()` instead of `readToken`. A request captures the session when it is made, not when the interceptor runs; the client's cancel scope was captured then already and stays the client's. A 401 is reported to that handle; a closed handle ignores it. This replaces `onUnauthorized(token)`.

- A request whose session has ended is not sent. Sending it without a credential would make a write of that user a guest's.
- The handle gives its credential while the session ends, until the credential is cleared, so that logout hooks can still call the server.
- The handle answers a 401 with "not over" for a credential that was replaced since. Otherwise it reads the store once and takes over a newer secret that another isolate stored for this session. It does not take it over while another change runs, which may be a `commit` that holds the request; the next 401 does.
- Until the logout hooks are registered, `Nimvello.boot()` lets no 401 end the session (`AuthService(canEndSession:)`).

## Compatibility

| Kept | `login`, `signIn`, `answer`, `cancelChallenge`, `logout`, `check`, `user`, `userAs`, `state`, `isAuthenticated`, `status`, `link`, `sessionExpired`, `secureStorageError`, `AuthDriver`, `AuthSink`, offline restore, time-limited hooks, documented secure-storage behaviour |
|---|---|
| Breaks | Sign-in over a live session throws. `LogoutAware` needs an `id`. A custom `TokenStore` must implement `SessionSecretStore` (`read`, `write`, `delete` by key). `onUserReplaced` is removed |
| Deprecated | `hasStoredUser`, `storedUserId` (read from `dataOwner` until WP 4.2) |

**Data migration:** on first boot, copy `velora.auth.*` into the record and a per-session secret, then delete the old keys. An app rolled back to an older version has to sign in again. Old keys next to a record without `hasLegacy` mean that it did: on the next upgrade they are moved like the first time when they are the same user's or no data was left, and otherwise nobody owns the data and nobody is signed in.

## Proof

Behaviour tests with a fake secret store and record store that fail or stall at each write. For every write and await in open, refresh, end and boot: stop there, build a new machine over the same stores, and assert:

1. One user's data is never open under another user's session.
2. No credential of an ended session is sent.
3. A failed or slow write does not lose the current credential.
4. Pending cleanup is still recorded.

A real-device check of the Keychain and Keystore paths is needed; fakes do not show platform behaviour.

## Delivery

After WPs 2.2 and 2.3 are merged, since both contracts change here.

| PR | Content |
|---|---|
| 1 | Types and the serialized machine over today's storage; refuse sign-in over a live session |
| 2 | Session record, per-session secrets, data migration |
| 3 | Cleanup result, hook ids, `dataOwner` |
| 4 | Request session in `ApiHttpClient` |

PR 1 to 3 close the #192 gaps. Each removes the flags it replaces.

## Decisions

| # | Question | Decision | Cost |
|---|---|---|---|
| 1 | Cleanup still pending and a different user signs in | Refuse the sign-in | A hook that always fails blocks account switching until the app fixes it or wipes its data |
| 2 | Token per request | Keep it in memory; re-read storage once after a 401 before ending the session | A token refreshed by a background isolate is picked up only after one failed request |
| 3 | Custom `TokenStore` | Require `SessionSecretStore` | Breaking change. The alternative, an adapter over one slot, keeps the overwrite gap |
