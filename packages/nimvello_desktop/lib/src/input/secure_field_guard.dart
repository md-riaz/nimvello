/// Outcome of checking whether the focused input is a secure/password field.
enum SecureFieldStatus {
  /// Focused element was inspected and is a regular (non-password) control.
  standard,

  /// Focused element is a password or secure text field.
  secure,

  /// Inspection could not determine the field type (e.g. unsupported platform,
  /// missing accessibility permission, or no focused element).
  unavailable,
}

/// Result of inspecting the currently focused input in the foreground app.
final class SecureFieldCheck {
  const SecureFieldCheck({
    required this.status,
    this.reason,
    this.controlType,
  });

  /// Inspection outcome.
  final SecureFieldStatus status;

  /// Human-readable diagnostic reason when [status] is
  /// [SecureFieldStatus.unavailable].
  final String? reason;

  /// Native role or control class name observed during inspection, if any.
  final String? controlType;

  /// Whether the focused input is confirmed to be a password / secure field.
  bool get isSecure => status == SecureFieldStatus.secure;

  /// Whether inspection succeeded (either [standard] or [secure]).
  bool get isAvailable => status != SecureFieldStatus.unavailable;

  @override
  bool operator ==(Object other) =>
      other is SecureFieldCheck &&
      other.status == status &&
      other.reason == reason &&
      other.controlType == controlType;

  @override
  int get hashCode => Object.hash(status, reason, controlType);

  @override
  String toString() =>
      'SecureFieldCheck(status: ${status.name}, '
      'controlType: $controlType, reason: $reason)';
}

/// Guards text injection against focused password / secure fields.
abstract interface class SecureFieldGuardPort {
  /// Inspects the currently focused element in the foreground application.
  Future<SecureFieldCheck> checkFocusedField();
}
