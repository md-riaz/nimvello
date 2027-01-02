# nimvello_lints

Dart analyzer rules for Nimvello apps:

- `obx_missing_reactive_read` — an Rx object passed into an `Obx` child without a `.value` read.
- `obx_with_no_reads` — an `Obx` whose builder reads no observable. Interpolation, loops, spreads, operators, `call()`, and helpers of the same file count as reads; so does a helper in another file. The checks of `Nimvello.permission` (`PermissionService`) and `Nimvello.theme.mode` (`NimvelloTheme`) count too.
- `rx_in_build_without_obx` — a `.value` read in `build()` outside `Obx`.
- `ever_in_widget_build` — GetX's `ever()` / `once()` / `debounce()` / `interval()` registered inside `build()` or a widget builder.
- `hardcoded_ui_color` — hardcoded colors in UI files; use theme or status colors.
- `hardcoded_spacing` — nonzero spacing literals in UI files; use design tokens.

Add the plugin to your app's `analysis_options.yaml`:

```yaml
plugins:
  nimvello_lints:
    path: ../../packages/nimvello_lints
```

Set `path` to the plug-in directory in your Nimvello checkout, relative to the options file. Restart your IDE's Dart Analysis Server after changing the configuration. `dart analyze` and `flutter analyze` report the same rules on the command line.

When migrating, remove `custom_lint` and `nimvello_lints` from your app's dev dependencies and remove the `custom_lint` entry under `analyzer.plugins`. Use `// ignore: nimvello_lints/rule_name` to suppress a diagnostic at a specific line. The rule names above carry forward.
