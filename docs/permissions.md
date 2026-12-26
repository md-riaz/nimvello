# 5 — Permissions

**What you'll do:** Gate UI affordances by server-assigned roles and permissions, read permission state in code, and seed test permissions for local dev.

---

## How it works

Nimvello's permission system is a **frontend convenience layer** — it hides or disables UI that the user doesn't have access to. Your backend must still enforce every access rule. Frontend checks are never a security boundary.

`PermissionService` reads the current user's roles and permissions from `Nimvello.auth.user` after login. Your `/auth/me` endpoint returns the arrays; Nimvello reads whatever strings your API provides.

## Checking in code

```dart
// Check a permission
if (Nimvello.permission.can('users.create')) {
  // show the create button
}

// Check a role
if (Nimvello.permission.hasRole('admin')) {
  // show admin settings
}
```

## Gating widgets

Use `Can` to conditionally show a subtree based on a permission, or `RoleOnly` for a role:

```dart
// Show only to users with the 'users.delete' permission
Can(
  permission: 'users.delete',
  child: IconButton(
    onPressed: controller.deleteUser,
    icon: const Icon(Icons.delete),
  ),
)

// Show only to the 'admin' role
RoleOnly(
  role: 'admin',
  child: const AdminPanel(),
)

// With a fallback when permission is absent
Can(
  permission: 'users.create',
  child: const CreateUserButton(),
  fallback: const SizedBox.shrink(),
)
```

Both widgets are reactive — they rebuild automatically if permissions change after a token refresh.

## Feature flags

`Nimvello.feature` holds what the signed-in user may use (`features` of the user, applied at boot, login and `Nimvello.auth.me()`) together with what the app enables:

```dart
Nimvello.feature.enable('beta');                      // until logout
Nimvello.feature.enable('dark', keepOnLogout: true);  // for the app's lifetime
```

A new user list never removes what `enable()` added. `disable()` removes a flag until it is enabled again or the next user list names it. A logout ends every flag except those with `keepOnLogout`.

## Permission naming

Permissions follow a `resource.action` convention:

```
users.view      users.create    users.edit      users.delete
reports.export  billing.manage  settings.write
```

You define the strings in your backend and return them in the `/auth/me` response. There is no hardcoded permission list in the framework.

## Seeding for local dev

If you [build against a mock repository](getting-started.md#build-ui-without-a-backend), give your mock user roles and permissions so screens reflect real access levels while building:

```dart
// In your mock auth data source
const mockUser = AuthUser(
  id: 1,
  name: 'Demo User',
  email: 'demo@example.com',
  roles: ['admin'],
  permissions: [
    'users.view',
    'users.create',
    'users.edit',
    'users.delete',
    'reports.export',
  ],
);
```

To test a restricted user, remove permissions from the seed and verify that `Can` widgets hide the correct affordances.

---

**Next:** [6 — Notifications →](notifications.md)
