# Localization

Texts live in `lang/<locale>.json`, as in Laravel. A new app from `nimvello new` has `lang/en.json` and is set up for more languages.

## Write and read texts

```json title="lang/en.json"
{
  "posts": {
    "title": "Posts",
    "created": "Created by :name"
  }
}
```

```dart
Text('posts.title'.trans())
Text('posts.created'.trans({'name': post.author}))
```

`:name` is replaced by the value given for `name`. A key that the current language lacks is read from the first language. A key that no language has is shown as it is.

GetX's own `.tr` reads the same texts, but fills placeholders written as `@name`. Use `.trans()`.

## Texts of generated pages

In an app with `lang/en.json`, `make:auth` and `make:module` put the texts of their pages there, and the pages read them with `.trans()`:

```json title="lang/en.json"
{
  "common": {"save": "Save", "cancel": "Cancel"},
  "posts": {"title": "Posts", "create": "Create Posts", "name": "Name"}
}
```

Every other file in `lang/` gets the same English texts, ready to translate. A text that is already there stays. A module that was made with plain texts keeps them when you run the command again. A run that adds no new file to a module leaves `lang/` as it is. A language file that is not a JSON object stops the command before it changes anything.

## Add a language

```sh
nimvello make:lang bn
```

This copies `lang/en.json` to `lang/bn.json` for you to translate, and adds `'bn'` to `locales` in `lib/main.dart`. When it can't find that list it prints the line to add. A region is written as `pt_BR`.

## Switch the language

```dart
await Nimvello.setLocale('bn');
```

Every page shows the new language at once, and the app starts with it from then on. `Nimvello.locale` is the current `Locale`.

Only the current and the first language are read before the first frame, and the others right after it, so switch with `setLocale`, not with `Get.updateLocale`.

An app where nobody has chosen yet starts with the first language of the device that is in `locales`, else with the first of `locales`.

## Validation messages

The default messages of the [form rules](forms.md#rules) are English. Translate each one with the name of its rule:

```json title="lang/bn.json"
{
  "validation": {
    "required": "এই ঘরটি পূরণ করুন।",
    "email": "সঠিক ইমেইল দিন।",
    "min": "কমপক্ষে :min অক্ষর দিন।",
    "max": "সর্বোচ্চ :max অক্ষর দেওয়া যাবে।",
    "confirmed": "দুটি মান মেলেনি।"
  }
}
```

`min`, `max` and `between` have a second text for numbers. Because a dot separates levels, write it as a whole key next to the group: `"validation.min.numeric": "কমপক্ষে :min দিন।"`. `NimvelloValidator.messages` lists every key with its English text.

Texts that come from your API are in the language the API answers in.

## Set up an existing app

1. Write `lang/en.json`.
2. List the folder in `pubspec.yaml`:

    ```yaml
    flutter:
      assets:
        - lang/
    ```

3. Name the languages in the config. The first is the default:

    ```dart
    await Nimvello.boot(
      config: const NimvelloConfig(
        appName: 'My App',
        apiBaseUrl: 'https://api.example.com/api',
        locales: ['en'],
      ),
    );
    ```

4. Pass them to the `MaterialApp` of `material_ui`, which has the translations of Flutter's own widgets:

    ```dart
    MaterialApp(
      locale: Nimvello.locale,
      supportedLocales: Nimvello.supportedLocales,
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      // ...
    )
    ```

An app without `locales` loads no files and works as before.

## In tests

`Nimvello.testBoot()` has no languages, so pages show the keys. Name them to test with the texts:

```dart
await Nimvello.testBoot(locales: ['en']);
```

## Limits

- All languages are loaded at start.
- There are no plural forms. Use two keys, such as `posts.one` and `posts.many`.
- The sample screens of `nimvello new --with-users` and the pages of `make:notifications` are in plain English.
- For the App Store to list the languages, add them to `CFBundleLocalizations` in `ios/Runner/Info.plist`.
