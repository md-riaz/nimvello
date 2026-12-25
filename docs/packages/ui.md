# nimvello_flutter_ui

An optional Material theme foundation independent of core and usable alongside other UI libraries. Use Flutter's native widgets for standard controls. The package re-exports `package:material_ui/material_ui.dart` from its `nimvello_flutter_ui.dart` entrypoint, so one `package:nimvello_flutter_ui/nimvello_flutter_ui.dart` import provides both Material widgets and Nimvello UI APIs. See [architecture](../architecture.md).

<!-- generated:ui-layers source=packages/nimvello_flutter_ui/components.json — do not edit; run tool/check_docs.sh --write -->
| Layer | Focus | Exports |
|---|---|---|
| 1 | Theme and components | `ThemePreset`, `SurfacePalette`, `InputDecorationStyle`, `ResponsiveDensity`, `DesignTokens`, `StatusTone`, `StatusColors`, `StatusColorPair`, `AdaptiveShell`, `AdaptiveCard`, `ShellBreakpoint`, `ShellDestination`, `ResponsiveDataTable`, `ResponsiveDataColumn`, `ResponsiveDataTableLabels`, `TableSortState`, `Skeleton`, `EmptyState`, `InlineAlert`, `MasterDetail`, `SurfaceCard`, `ContextMenuRegion`, `SearchField`, `DateFormField`, `CheckboxFormField`, `SwitchFormField`, `ExpansionSection` |
<!-- /generated:ui-layers -->

## Presets and native widgets

```dart
MaterialApp(
  theme: ThemePreset.aurora.light(),
  darkTheme: ThemePreset.aurora.dark(),
  themeMode: ThemeMode.system,
);
```

Presets are `aurora`, `meadow`, `neutral`, and `corporate`. Their `light()` and `dark()` methods accept `colorScheme`, `seedColor`, `visualDensity`, `textTheme`, `fontFamily`, `tokens`, `statusColors`, `extensions`, `surfacePalette`, `radiusSm`, `radiusMd`, `radiusLg`, `inputStyle`, and `inputDecorationTheme`; `colorScheme` takes precedence over `seedColor`. You can also derive a custom preset with `ThemePreset.aurora.copyWith(...)` (including `lightSurfacePalette`, `darkSurfacePalette`, `lightStatusColors`, `darkStatusColors`, `radiusSm`, `radiusMd`, `radiusLg`, `spacingMd`, and `inputStyle`). Pass overrides to the preset method rather than calling `ThemeData.copyWith(colorScheme: ...)` so component themes re-derive from the final scheme and tokens. Any `extensions` passed are merged alongside `DesignTokens` and `StatusColors`.

Use `SurfacePalette` (or built-ins like `SurfacePalette.slateLight` / `slateDark`, `SurfacePalette.neutralLight` / `neutralDark`, and `SurfacePalette.fromSeed(...)`) to override the 17 neutral and surface roles of the generated `ColorScheme`. Use `InputDecorationStyle` (or `InputDecorationStyle.outlined(...)`) to customize input fill colors, padding, and outline borders without rewriting every border state.

`ResponsiveDensity` applies compact density below 600 logical pixels, standard density from 600–839, and comfortable density from 840 up (Expanded 840–1023 and Desktop 1024+). It follows available layout width, so a separate Compact Mode toggle is unnecessary. Put it below `MaterialApp`'s theme to opt in; pass `visualDensity` to override density explicitly:

```dart
MaterialApp(
  theme: ThemePreset.aurora.light(),
  home: ResponsiveDensity(
    child: const HomePage(),
    // Optional: force a density at every width.
    // visualDensity: VisualDensity.standard,
  ),
);
```

`DesignTokens.of(context)` reads spacing, radius, elevation and motion. `StatusColors.of(context)` provides success, warning, info and error `StatusColorPair`s; select one with `forTone(StatusTone.warning)`. Both require a preset theme.

Composite exports: `AdaptiveShell`, `ShellBreakpoint`, `ShellDestination`, `ResponsiveDataTable`, `ResponsiveDataColumn`, `ResponsiveDataTableLabels`, `TableSortState`, `Skeleton`, `EmptyState`, `InlineAlert`, `MasterDetail`, `SurfaceCard`, `ContextMenuRegion`, `SearchField`, `DateFormField`, `CheckboxFormField`, `SwitchFormField`, and `ExpansionSection`.

`ContextMenuRegion` opens its caller-provided menu on secondary click or touch long press. Focus a child trigger to invoke it with the platform context-menu key or Shift+F10; an optional `semanticLabel` exposes the same action to assistive technology without adding a tab stop:

```dart
ContextMenuRegion<String>(
  semanticLabel: 'Open row actions',
  items: const [PopupMenuItem(value: 'copy', child: Text('Copy'))],
  onSelected: copyRow,
  child: ListTile(title: Text(row.title)),
)
```

## Adaptive shell layout

`AdaptiveShell` chooses navigation from its available width. Apps that want the same three tiers elsewhere can call `ShellBreakpoint.forWidth(constraints.maxWidth)` inside a `LayoutBuilder`. The shell defaults to 600 and 840 logical pixels. If the app needs different thresholds, define them once in the app and pass them to both the shell and the classifier.

The shell preserves its `body` subtree across width changes. To keep each tab mounted when changing destinations, pass an `IndexedStack` as `body` and use the same selected index for the stack and shell. Keep the children in destination order, as in the `examples/desktop_readiness` app.

The compact app bar keeps the drawer, end drawer, and back buttons that `AppBar` implies; set `automaticallyImplyLeading: false` on the app bar to hide the leading one. The navigation rail scrolls its destinations when the window is too short. A `railTrailing` wrapped in `Expanded` or `Flexible` is pinned to the bottom of the rail without its flex.

## Master-detail and alerts

`MasterDetail` pushes the detail as a route below its `breakpoint`. If it becomes wide while that route is on top, the route is removed and the selection moves into the detail pane. The detail widget is built anew there, so keep state that must survive in a parent.

`InlineAlert` has an English `closeLabel` (`Dismiss`) and announces the status name; pass `closeLabel` and `statusLabel` to localize them.

## Component guidance

Run `nimvello component AdaptiveShell`, `nimvello component ResponsiveDataTable`, `nimvello component SearchField`, or `nimvello component ExpansionSection` before wiring these surfaces. Their installed registry entries include curated `keyboard`, `labels`, and `themeOverrides` notes, also available as `data.guidance` with `--json` and retained with `--detail brief`. See [Agent Tooling](../agent-tooling.md#nimvello-component) for the additive metadata contract.

- **Adaptive shell:** Material navigation handles focus and activation; there are no shell-wide destination shortcuts. Supply meaningful `ShellDestination.label` text and label custom icon actions. Use navigation themes, `ColorScheme`, `railBackgroundColor` (for the navigation rail, which defaults to `colorScheme.surfaceContainerLow`), and `backgroundColor`, rather than assuming every color comes from a navigation theme.
- **Data table:** Up/Down move between rows, Enter activates the row action (or selection fallback), and Space toggles enabled selection. Supply column labels, `rowLabel`, and accessible custom actions. This custom table reads `ColorScheme`, `TextTheme`, and `DesignTokens`, not `DataTableTheme`. Built-in loading, empty, selection, and sorting text is English; pass `labels: ResponsiveDataTableLabels(...)` to localize it.
- **Existing form surfaces:** `SearchField` submits to both supplied submit/search callbacks; avoid duplicate side effects. Supply a descriptive hint and app-owned semantics for a persistent label. Its clear tooltip and explicit decoration geometry are not configurable. `ExpansionSection` delegates interaction to `ExpansionTile`; label child Material form fields with `InputDecoration.labelText` and preserve floating-label space when overriding `childrenPadding`. Forms use Material fields, plus the three [form fields](#form-fields) that Material lacks.

These notes describe current APIs and limits; applications still verify keyboard traversal, screen-reader labels, contrast, and large text in their own compositions.

## Search and form sections

`SearchField` provides a themed, borderless search pill with clear and submit actions:

```dart
SearchField(
  hintText: 'Search contacts',
  onChanged: controller.filter,
  onSearch: controller.search,
)
```

Use `ExpansionSection` when a collapsible section contains floating-label form fields. Its top content inset keeps labels clear of the tile boundary, including at larger text scales:

```dart
ExpansionSection(
  title: const Text('Filters'),
  children: [
    DropdownButtonFormField<String>(
      decoration: const InputDecoration(labelText: 'Status'),
      items: statuses,
      onChanged: selectStatus,
    ),
  ],
)
```

For a custom keypad, disable the platform keyboard with `TextInputType.none` and provide your own keypad buttons to update the controller:

```dart
TextField(
  controller: phoneController,
  keyboardType: TextInputType.none,
  readOnly: false,
)
```

## Form fields

Material has `TextFormField` and `DropdownButtonFormField`. This package adds a date, a checkbox and a switch field. All three are `FormField`s with `initialValue`, `validator`, `onSaved`, `onChanged` and `enabled`, and show their error when the surrounding `Form` is validated:

```dart
DateFormField(
  decoration: const InputDecoration(labelText: 'Birthday'),
  firstDate: DateTime(1900),
  lastDate: DateTime.now(),
  validator: (date) => date == null ? 'Pick a date' : null,
  onSaved: (date) => birthday = date,
),
SwitchFormField(
  title: const Text('Send me news'),
  onSaved: (value) => news = value ?? false,
),
CheckboxFormField(
  title: const Text('I accept the terms'),
  validator: (value) => value == true ? null : 'Accept the terms to continue',
),
```

`DateFormField` opens Material's date picker and shows the date in the format of the app's locale. In a checkbox or switch field, an error takes the place of the `subtitle`. For Laravel-style rules and server errors, see [Forms](../forms.md).

## Fonts

Presets use the platform font. Declare your font under `flutter: fonts:` in the app's pubspec, then pass `fontFamily:` (or a custom `textTheme:`) to `light()` / `dark()` or `ThemePreset.copyWith(...)`.

A copy keeps its preset's `dynamicSchemeVariant` and `denseListTiles`, so a copy of `neutral` stays monochrome and one of `corporate` stays dense. A new seed color, in `copyWith` or `light()` / `dark()`, replaces the monochrome variant with `tonalSpot`.

## Persist theme mode

After `Nimvello.boot`, store the mode name in `StorageService` and bind it to the app root. Missing or unknown values fall back to system mode.

```dart
final storage = Nimvello.storage;
final saved = storage.get<String>('themeMode');
final mode = ThemeMode.values.firstWhere(
  (value) => value.name == saved,
  orElse: () => ThemeMode.system,
).obs;

Future<void> setThemeMode(ThemeMode value) async {
  mode.value = value;
  await storage.set('themeMode', value.name);
}

Obx(() => GetMaterialApp(
  theme: ThemePreset.aurora.light(),
  darkTheme: ThemePreset.aurora.dark(),
  themeMode: mode.value,
));
```

## Deleted wrappers

| Removed | Flutter replacement |
|---|---|
| `NimvelloButton` | `FilledButton`, `OutlinedButton`, `TextButton` |
| `NimvelloTextField` | `TextField`, `TextFormField` |
| `NimvelloCard` | `Card` |
| `NimvelloCheckbox`, `NimvelloSwitch`, `NimvelloRadioGroup` | `Checkbox`, `Switch`, `RadioGroup` and `Radio` |
| `NimvelloSelect`, `NimvelloSelectOption` | `DropdownMenu` |
| `NimvelloChip`, `NimvelloBadge`, `NimvelloAvatar` | `Chip`, `Badge`, `CircleAvatar` |
| `NimvelloDivider`, `NimvelloTooltip` | `Divider`, `Tooltip` |
| `NimvelloDialog`, `NimvelloBottomSheet`, `NimvelloToast` | `showDialog`, `showModalBottomSheet`, `ScaffoldMessenger.showSnackBar` |
| `NimvelloNavRail`, `NimvelloNavBar` | `NavigationRail`, `NavigationBar` |
| `NimvelloTabs`, `NimvelloStepper`, `NimvelloProgress`, `NimvelloListTile` | `TabBar`, `Stepper`, progress indicators, `ListTile` |
| `NimvelloScaffold` | `Scaffold` |
| `NimvelloSectionHeader` | `Row` with `TextTheme.titleMedium` |

See the [migration guide](../migration/v-next.md) for breaking changes.
