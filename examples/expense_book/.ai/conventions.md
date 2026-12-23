# Conventions

Feature modules live in `lib/app/modules/<module>`.

CRUD module layout:
- `<module>_module.dart` local dependency factory and route constants/helpers.
- `<module>_model.dart` DTO/domain model.
- `<module>_repository.dart` API access.
- `<module>_controller.dart` view controller.
- `pages/<module>_index_page.dart`, plus `show` and `form` pages for CRUD. The form page creates and edits.

`make:module --full` puts the files in `models/`, `data/`, `services/`, and `controllers/` instead, with a service, a data source, and separate `create` and `edit` pages.

Texts for the user are in `lang/<locale>.json`. Read them with `'posts.created'.trans({'name': name})`, and add a language with `nimvello make:lang <locale>`.

Do not import transitive packages directly from app code unless they are declared in `pubspec.yaml`.
