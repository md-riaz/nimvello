# desktop_readiness

Integrated desktop readiness reference app exercising Velora's public contracts (`velora`, `velora_ui`, `velora_db`, `velora_offline`, `velora_desktop`, `velora_realtime`, `velora_local_notifications`) across:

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

## Windows Packaging & Identity Rules

- **Development:** Use a stable reverse-DNS `appId` (`dev.velora.desktop_readiness`) for single-instance IPC, auto-start registration, and Windows toast AUMID.
- **Production:** Sign the MSIX with a trusted certificate and match `identity_name` / `publisher` in MSIX config to the Store or enterprise signing identity so toast activation and protocol launches resolve to the installed package.

## Verified Release Evidence

- **Toolchain:** Flutter `3.50.1` (baseline `>=3.47.0`), Dart `3.14.0` (baseline `>=3.13.0`).
- **Automated checks:** `flutter analyze` (0 errors), `flutter test` (`13/13` passing across boundary, scenario, realtime, and widget tests), `velora doctor` (all checks passing), `tool/check_docs.sh`, `tool/check_baseline.sh`, and `tool/pub_get_all.sh` (`--enforce-lockfile`).
- **Windows build:** `flutter build windows --debug` built `build\windows\x64\runner\Debug\desktop_readiness.exe`.
- **`flutter pub outdated`:** Direct dependencies are all up-to-date; `custom_lint` is pinned at `0.6.4` (`0.8.1` latest) for `velora_lints` analyzer compatibility, and 6 locked transitive dependencies (`nativeapi`/`nativeapi_flutter`/`cnativeapi` `0.6.2` → `0.6.3`, `tray_manager` `0.9.1` → `0.9.2`, `window_manager` `0.7.1` → `0.7.2`, `material_ui` `1.11.1` → `1.12.0`) have newer patch/minor releases available.
- **Platform limitations:** Automated CI covers deterministic simulated lifecycle/network/sleep-resume and Windows build; real hardware OS sleep/resume and signed MSIX Store-identity toast activation require manual verification on a target Windows 10/11 machine.
