# ADR: live realtime connection dependency

Status: accepted for the bounded raw transport slice of [#56](https://github.com/md-riaz/nimvello/issues/56), not closure of [#59](https://github.com/md-riaz/nimvello/issues/59).
Audit and executable verification: 2026-12-01, Windows x64, Flutter 3.50.1 / Dart 3.14.0.
Base: `7478f0f4da86be7e2c2e5017e7dc5b4060625087` (main).

## Decision

Pin **resilient_ws 0.1.0** unchanged as the sole live socket/reconnect owner. Its public token callback, connector, network stream, forced reconnect and terminal close-code handling cover this slice without another retry loop. Nimvello adds a raw connection interface, state mapping, lifecycle calls and fixed error categories. Buffer capacity is zero; heartbeat and subscription APIs are not enabled. Backend protocols, durable work and application reconciliation stay outside this adapter, consistent with [architecture](../architecture.md).

This selection promotes the previous spike recommendation only for that bounded surface. The package is young, despite recent maintenance; it is not evidence of mature deployment history or full desktop readiness. Exact pinning and the deterministic adapter tests limit upgrade uncertainty. Re-audit before changing the pin.

## Candidate audit and reused evidence

Existing historical worktrees were inspected and their executables rerun in place, rather than rebuilding the spike harnesses. These commits are historical local evidence, not prerequisites for running the production tests in this checkout. Historical files below use Git object notation (commit:path), readable with git show when those commits are retained; they are not paths in the current tree:

| Candidate / evidence commit | Observed result on rerun | Decision |
|---|---|---|
| `web_socket_client 0.2.1`, `a7bd4c8bee6a487b80e69f499dbb66ba240f681b`, `a7bd4c8bee6a487b80e69f499dbb66ba240f681b:tool/spikes/web_socket_client_56/bin/spike.dart` | `dart run --enable-asserts bin/spike.dart`: connect/reconnect/message and terminal close pass; analyze clean | Maintained MIT baseline, but immutable endpoint/credentials and no force-reconnect/network pause API; rejected for this lifecycle slice |
| `resilient_ws 0.1.0`, `bea2bef180d7a4c0743611b675dd7dd936d7af16`, `bea2bef180d7a4c0743611b675dd7dd936d7af16:tool/spikes/resilient_ws_56/test/resilient_ws_56_test.dart` | 8 tests pass; analyze clean | Selected: fresh tokens, bounded backoff, subscription restore, heartbeat, network gating and forced reconnect exercised by existing spike |
| Auth-gap follow-up, `ed4cddece5e9d00bde4489b25363b1701cc4fa93`, `ed4cddece5e9d00bde4489b25363b1701cc4fa93:tool/spikes/resilient_ws_auth_56/test/resilient_ws_auth_56_test.dart` | 9 tests pass; analyze clean | Reused proof that HTTP 401 is generic and raw reasons leak; do not adopt its experimental exception-string classifier |
| `web_socket_channel 3.0.3` | Existing spikes exercise it transitively | BSD-3-Clause Dart-team transport, not a recovery owner; no separate direct production dependency |
| `action_cable 1.3.0` | No backend-specific spike selected or rerun | Backend-specific MIT candidate; historical audit records 2024 release and auth/disconnect issues; deferred until an ActionCable adapter is requested |
| `async_cable 1.2.2` | Dart `<3.0.0` constraint from issue audit | Rejected as incompatible; never recommended |

Historical decision files read: `a7bd4c8bee6a487b80e69f499dbb66ba240f681b:docs/decisions/web_socket_client_56.md` at `a7bd4c8`, `bea2bef180d7a4c0743611b675dd7dd936d7af16:docs/decisions/realtime-package.md` at `bea2bef`, and `ed4cddece5e9d00bde4489b25363b1701cc4fa93:tool/spikes/resilient_ws_auth_56/README.md` at `ed4cdde`. In the retained sibling worktrees, rerun with `dart test -r expanded` and `dart analyze` in each resilient spike directory, and the command above for web_socket_client. New checkout verification uses the tests committed under `packages/nimvello_realtime/test/`; no historical worktree is required.

The selected [pub archive](https://pub.dev/packages/resilient_ws/versions/0.1.0) is MIT, published 2026-09-30, SHA-256 `b1e225f901b7716b9f72b36a75b3490b42d075300eff6bf13278f5d1628bc7d9`. Rechecked pub API: 0.1.0 remains latest. Rechecked [upstream](https://github.com/AbdeldjalilChougui/resilient_ws): not archived, MIT license, pushed 2026-11-19, zero open issues; unpublished 0.1.1 development remains outside the pin. No fork or patch is used. Runtime transitive dependencies resolve to `web_socket_channel 3.0.3` and `http 1.6.0`.

The historical web_socket_client audit records MIT, release 0.2.1 on 2025-05-22, release commit `a1111df`, archive hash `394789177aa3bc1b7b071622a1dbf52a4631d7ce23c555c39bb2523e92316b07`, and upstream issues [9](https://github.com/felangel/web_socket_client/issues/9), [31](https://github.com/felangel/web_socket_client/issues/31), [75](https://github.com/felangel/web_socket_client/issues/75) for wake, URI refresh and handshake authentication. These are historical audit facts, not a claim that issue status was rechecked today.

## Tested public behavior

Eleven fake-clock tests run the actual selected dependency behind its connector seam: state/frame mapping, validation, send rejection without buffering, sanitized failures, terminal stream closure, automatic retry with fresh bearer headers, forced/coalesced resume, offline invalidation during credential resolution, return online while service is unreachable, permanent auth/policy closes, provider-declared rejection, and stale handshake invalidation after reconnect/close. No unit test sleeps or uses public network access.

One additional public-API loopback integration test exercises the production connector, real WebSocket upgrade, native bearer headers, raw send/receive and new credentials/socket on resume. Existing poller and HTTP tests are unchanged. `dart analyze` and `flutter test`: clean, 26 tests pass. `flutter pub outdated`: direct dependencies current; newer test/dev transitive releases exist but current versions are newest resolvable with the installed Flutter SDK.

## Limits and next gates

- The dependency has no structured handshake-status classifier. HTTP 401/403 failures are retried like network failures, without being mislabeled as unauthorized; they stop only if the app sets `maxAttempts`. The original default of 5 closed the connection for good after a short outage, so retries are now unlimited by default. Provider-declared session rejection and post-upgrade 4401/4403 stop immediately. No unstable error-text parsing or custom retry policy is introduced.
- Raw dependency exceptions, stack traces and close reasons are discarded. The application data stream is not a diagnostics stream.
- Native header authentication only; a browser auth contract is deferred. Endpoint changes require a new connection. Credential providers own their own timeout/cancellation work; late results are invalidated by the dependency.
- The dependency's network flag alone leaves open sockets alive, so `offline()` first sends the offline flag, then uses its own `reconnect()` to drop the socket while attempts remain paused. No second scheduler is needed.
- Resume coalesces while its attempt is pending. An application should register lifecycle listeners once. `examples/desktop_readiness` now exercises the client with an in-memory simulated connection, history and checkpoint, including connectivity and resume signals; this does not verify actual Windows suspend/resume.
- The additive `RealtimeClient` coordinates injected history/checkpoints and awaited acceptance over this unchanged connection. Its stable-ID cache and bounded inbound backlog add no transport scheduler. Only ordered history advances checkpoints; see the [client contract](../packages/realtime.md#missed-event-recovery-client) for replay and failure semantics.
- The client tracks topics and restores them on each connection through host callbacks, awaiting subscription readiness before history recovery. Backend wire formats and acknowledgements remain host-owned; the dependency's subscription API is not exposed. See the [client contract](../packages/realtime.md#missed-event-recovery-client).
- Optional `RealtimeHeartbeat` delegates application-level ping/pong and idle-dead-connection detection directly to `resilient_ws`'s `Heartbeat` (no custom timer or second reconnect scheduler).
- Durable outgoing mutations and full #56 protocol API remain deferred. Existing spike proof of dependency behavior does not claim deferred features ship in Nimvello.
- Issue #54 and package-splitting work are explicitly excluded. The generated dependency table changes only to reflect this new direct dependency.
