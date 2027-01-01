# Forms

A form needs three things: a controller that extends `NimvelloFormController`, a `Form` with the controller's `formKey`, and a validator from `rules()` on each field.

```dart
class ProfileController extends NimvelloFormController {
  final ProfileRepository repository;
  final email = TextEditingController();

  ProfileController(this.repository);

  Future<void> save() async {
    if (!validateForm()) return;
    await run(
      () => repository.save({'email': email.text.trim()}),
      successMessage: 'Saved',
    );
  }

  @override
  void onClose() {
    email.dispose();
    super.onClose();
  }
}
```

```dart
Form(
  key: controller.formKey,
  child: Column(
    children: [
      TextFormField(
        controller: controller.email,
        decoration: const InputDecoration(labelText: 'Email'),
        validator: controller.rules('email', 'required|email|max:255'),
      ),
      FilledButton(onPressed: controller.save, child: const Text('Save')),
    ],
  ),
)
```

`validateForm()` checks every field, shows the messages, and returns whether the form can be sent. `NimvelloFormController` is a `NimvelloController`, so `run()`, `loading` and `errorMessage` work as usual.

`nimvello make:auth` and `nimvello make:module <name> --crud` generate forms that work this way.

## Errors from the server

When the server refuses the data and names the fields, as Laravel's 422 answer does, `run()` puts each message under the field with the same name. The first argument of `rules()` is that name:

```json
{
  "message": "The email has already been taken.",
  "errors": {"email": ["The email has already been taken."]}
}
```

`Nimvello.feedback` also gets the translated text of a `ValidationFailure`, not the server's `message`; pass `reportError: false` to `run()` to show only the field messages. The next `validateForm()` or `run()` removes the server's messages.

For a field that only the server checks, leave the rules out: `controller.rules('coupon')`. To show a message elsewhere, read `controller.firstError('coupon')` in an `Obx`.

## Rules

Separate rules with `|`, as in Laravel. The first rule that fails gives the message.

| Rule | Passes when the value |
|---|---|
| `required` | is not empty |
| `accepted` | is `true`, `1`, `on` or `yes` |
| `email` | looks like an email address |
| `url` | has a scheme and a host |
| `date` | is an ISO 8601 date, such as `2026-12-23`, or a `DateTime` |
| `numeric` | is a number |
| `integer` | is a whole number |
| `alpha_num` | has only letters and digits, in any script |
| `digits:4` | is exactly 4 digits |
| `min:3`, `max:255`, `between:3,20` | is within the limit |
| `in:draft,published` | is one of the options |

- `min`, `max` and `between` compare the number when `numeric` or `integer` is in the same string, and the length of the text otherwise.
- An empty value passes every rule except `required` and `accepted`.
- Text is trimmed before the check.
- An unknown rule throws an `ArgumentError` when the form is built.

`NimvelloValidator.rules('required|email')` gives the same validator without a controller. For a check that no rule covers, write the validator yourself and put `rules()` last, so that the server's message still shows:

```dart
final serverError = controller.rules('password_confirmation');

TextFormField(
  validator: (value) =>
      Nimvello.validator.confirmed(value, controller.password.text) ??
      serverError(value),
)
```

## Other fields

`rules()` works with every `FormField`, including Material's `DropdownButtonFormField`. `nimvello_flutter_ui` has a [date, checkbox and switch field](packages/ui.md#form-fields):

```dart
CheckboxFormField(
  title: const Text('I accept the terms'),
  validator: controller.rules('terms', 'accepted'),
  onSaved: (value) => controller.terms = value ?? false,
)
```

`onSaved` runs when you call `controller.formKey.currentState?.save()`.

## Test a form controller

`validateForm()` and a 422 in `run()` look for the form, which needs a Flutter binding. Use `testWidgets`, or call `TestWidgetsFlutterBinding.ensureInitialized()` first in a plain `test`. Without a form on the screen, `validateForm()` returns `false`.
