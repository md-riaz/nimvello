# desktop_readiness

Integrated desktop readiness reference app exercising Nimvello's public contracts (`nimvello`, `nimvello_flutter_ui`, `nimvello_db`, `nimvello_offline`, `nimvello_desktop`, `nimvello_realtime`, `nimvello_local_notifications`) across:

- **Adaptive shell + master-detail + controlled 2-step edit wizard**
- **Backgrounding & tray restore** (preserving navigation, selection, and unsaved wizard state)
- **Offline durable mutation queue** (`pending`, `synchronizing`, `conflict`, `permanentFailure`, idempotent replay, restart survival)
- **OS sleep/resume recovery** (coalesced signals, forced reconnect, cursor reconciliation, duplicate event deduplication)
- **Provider-neutral notification activation** (cold start, foreground, tray-hidden, duplicate activation ID deduplication, malformed payload safety)
- **Secret-redacted diagnostics**

## Support Matrix

| Target | Minimum OS | Status | Notes |
|---|---|---|---|
| Windows (x64) | Windows 10 (19041) / Windows 11 | Tier 1 (verified build & automated tests) | Tray icon & native Windows toast require packaged identity or dev AppUserModelID |

## Commands

```sh
cd examples/desktop_readiness
flutter pub get
flutter analyze
flutter test
flutter build windows --debug
```

## Windows startup

`windows/runner` uses the startup support of `nimvello_desktop`. Try it with a built app:

| Arguments | What you should see |
|---|---|
| `--startup-delay=5` | The native startup window, then the app |
| `--startup-delay=30` | The startup window, and after 20 seconds **Try again** and **Exit** |
| `--startup-failure` | "The app could not start." with **Try again** and **Exit** |
| `--autostart` | Only the tray icon |
| none, twice | The first window comes forward, and the second process exits |

`python tool/windows_startup_smoke.py <path to desktop_readiness.exe>` from the repository root checks the same on a Windows machine. CI runs it for every change to `nimvello_desktop`.

## Windows Packaging & Identity Rules

- **Development:** Use a stable reverse-DNS `appId` (`dev.nimvello.desktop_readiness`) for single-instance IPC, auto-start registration, and Windows toast AUMID.
- **Production:** Sign the MSIX with a trusted certificate and match `identity_name` / `publisher` in MSIX config to the Store or enterprise signing identity so toast activation and protocol launches resolve to the installed package.

## Verified Release Evidence

- **Toolchain:** Flutter `3.50.1` (baseline `>=3.50.0`), Dart `3.14.0` (baseline `>=3.14.0`).
- **Automated checks:** `flutter analyze` (0 errors), `flutter test` (`13/13` passing across boundary, scenario, realtime, and widget tests), `nimvello doctor` (all checks passing), `tool/check_docs.sh`, `tool/check_baseline.sh`, and `tool/pub_get_all.sh` (`--enforce-lockfile`).
- **Windows build:** `flutter build windows --debug` built `build\windows\x64\runner\Debug\desktop_readiness.exe`.
- **`flutter pub outdated` at the time of the readiness audit** found newer patch or minor releases for six locked transitive dependencies (`nativeapi`, `nativeapi_flutter`, `cnativeapi`, `tray_manager`, `window_manager`, and `material_ui`).
- **Platform limitations:** Automated CI covers deterministic simulated lifecycle/network/sleep-resume and Windows build; real hardware OS sleep/resume and signed MSIX Store-identity toast activation require manual verification on a target Windows 10/11 machine.
