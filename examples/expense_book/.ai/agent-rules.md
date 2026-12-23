# Agent Rules

- Keep generated modules analyzer-friendly.
- Follow Page -> Controller -> Repository. Add a service or a data source only when `architecture.md` calls for one.
- Keep feature dependencies local to each module factory.
- Add routes in `lib/app/routes/app_routes.dart` and `app_router.dart` when exposing a module from app navigation.
- Avoid broad refactors while adding one feature.
