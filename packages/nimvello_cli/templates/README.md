# Templates

The files that `nimvello` writes into an app. The CLI reads none of them at run
time, so it also works from pub.dev, git, a path and `dart run`.
`packages/nimvello_cli/tool/embed_templates.dart` copies them into
`lib/src/generators/templates.g.dart`.

## Edit a template

1. Edit the `.tmpl` file. It is named after what it generates.
2. In `packages/nimvello_cli`, regenerate the embedded copy:

   ```sh
   dart run tool/embed_templates.dart
   ```

3. Run `dart test --ignore-timeouts`. When the generated output changed on
   purpose, update the goldens as `test/golden_test.dart` says and review the
   diff.
4. Commit the template, `templates.g.dart` and the goldens together.

CI runs `dart run tool/embed_templates.dart --check`, which fails when
`templates.g.dart` is stale. Never edit that file by hand.

A new template needs the `.tmpl` ending, so that the analyzer and the formatter
leave it alone. `app/main.dart.tmpl` becomes the constant `appMainDart`, which a
generator in `lib/src/generators/` renders.

## Placeholders

`{{name}}` is replaced by the value that the generator passes to `render`:

```dart
appReadmeMd.render({'title': title});
```

The values have to match the placeholders of the file exactly. A placeholder
without a value, a value without a placeholder, and a `{{` that starts no
placeholder are errors. There is no escape: pass a literal `{{` in as a value.

There are no conditions or loops. Compute such a part in the generator and pass
it as a value; give a long one a template of its own, as
`module/small/form_page_refused.dart.tmpl` is. A value is inserted as it is,
with the indentation and the line breaks it holds.

Line endings don't matter: the generated file has `\n` ends whatever the
checkout has.
