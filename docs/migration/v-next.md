# Next major migration

Core is UI-agnostic. Register a `FeedbackPresenter` (the shipped `MaterialFeedbackPresenter` or your own) with `Nimvello.boot(feedback: ...)`; `Nimvello.feedback` exposes it. Without one, messages are ignored and confirmation throws. See [architecture](../architecture.md).

| Removed or renamed | Replacement |
|---|---|
| `NimvelloApp` | App-owned `GetMaterialApp` or another root |
| `ThemeService`, core `NimvelloTheme` | App-owned `ThemeMode` and `ThemeData`; see [theme mode recipe](../packages/ui.md#persist-theme-mode) |
| `Nimvello.toast`, `Nimvello.dialog`, `Nimvello.loader`, `NimvelloToast`, `NimvelloDialog`, `NimvelloLoader` | `Nimvello.feedback` with an app presenter; render loading from controller `loading` |
| `run(showLoader: ...)` | Bind the page to `loading` |
| `run(showErrorToast: ...)` | `run(reportError: ...)` |
| Core `NimvelloEmptyState`, `NimvelloErrorView`, `NimvelloFormField`, `NimvelloLoadingButton` | App widgets or native Flutter widgets; use `errors` and `loading` |
| `NimvelloAttachmentChip`, `NimvelloAttachmentStrip`, `NimvelloAttachmentPickerSheet` | App-owned attachment UI; core attachment models and controller remain |
| Permission widgets and `Responsive` | App-owned widgets and layout breakpoints |
| `NimvelloThemePreset`, `NimvelloTheme`, `buildNimvelloTheme` | `ThemePreset`, `ThemePreset.aurora.light()` / `.dark()` |
| `NimvelloTokens`, `context.nimvelloTokens`, `NimvelloTokensContext` | `DesignTokens`, `DesignTokens.of(context)` |
| `nimvelloTextTheme` | App-owned `TextTheme` |
| `NimvelloStatus`, `NimvelloStatusColors`, `NimvelloStatusResolver` | `StatusTone`, `StatusColors`, `StatusColors.of(context)` |
| `NimvelloAdaptiveShell`, `NimvelloShellBreakpoint`, `NimvelloNavDestination` | `AdaptiveShell`, `ShellBreakpoint`, `ShellDestination` |
| `NimvelloDataTable`, `NimvelloDataColumn`, `NimvelloSortState` | `ResponsiveDataTable`, `ResponsiveDataColumn`, `TableSortState` |
| UI `NimvelloEmptyState`, `NimvelloSkeleton`, `NimvelloAlert` | `EmptyState`, `Skeleton`, `InlineAlert` |
| `Can` | Check `Nimvello.permission` in app-owned UI |
| `NimvelloResponsive`, `NimvelloResponsiveContext`, `Responsive` | Flutter `LayoutBuilder` / `MediaQuery` and app-owned breakpoints |
| `NimvelloLoadingOutlinedButton` | `OutlinedButton` driven by `loading` |
| `NimvelloMasterDetailShell`, `NimvelloStatusStrip`, `NimvelloPagination`, `NimvelloWizard` | App-owned layouts and controls |
| `NimvelloStep`, `NimvelloStepState` | Flutter `Step`, `StepState` |
| `NimvelloRadioOption` | App-owned values with Flutter `Radio` |
| `NimvelloButtonVariant`, `NimvelloButtonSize`, `NimvelloBadgeStyle` | Native button and badge styling |

The [native widget table](../packages/ui.md#deleted-wrappers) lists the deleted UI wrappers and their Flutter replacements. Migrate wrapper-specific options and enum values to the corresponding native widget configuration.

## Navigation

`NimvelloNav`, the type of `Nimvello.nav`, is now an `abstract interface class`. `NimvelloNav()` still builds the default one.

| Before | Replacement |
|---|---|
| `class X extends NimvelloNav` | `class X implements NimvelloNav`, passed to `Nimvello.boot(nav: X())`. `X` also has `isReady`, which a notification tap waits for |
| `NimvelloNav` as a `GetxService` | It has no GetX lifecycle |
| `Nimvello.nav.guard`, `.authOnly`, `.guestOnly()` | `Nimvello.guard`, `Nimvello.authOnly`, `Nimvello.guestOnly()` |
| `Get.arguments`, `Get.parameters` | `Nimvello.nav.arguments`, `.parameters` (the old calls still work; only these can be faked) |

Without a mounted navigator, `to`, `off`, `offAll` and `back` throw a `NavigationException`. Before, they did nothing in GetX test mode and threw a `String` otherwise. In a test without widgets, boot with `Nimvello.testBoot(nav: FakeNav())`.

## Analyzer configuration

Move `nimvello_lints` to the top-level `plugins` section in `analysis_options.yaml` and remove the legacy `custom_lint` setup. See [Toolchain baseline](../toolchain.md#analyzer-plugin).

## UI package name

Update your dependency to `nimvello_flutter_ui` and import `package:nimvello_flutter_ui/nimvello_flutter_ui.dart`. Update any git or path dependency to point to `packages/nimvello_flutter_ui`, then run `flutter pub get`. The CLI installs the package with `nimvello install nimvello_flutter_ui`.
