import 'package:flutter/foundation.dart';

/// Modifier keys that can be combined with a [HotkeyKey].
enum HotkeyModifier {
  control('Ctrl'),
  alt('Alt'),
  shift('Shift'),
  meta('Meta');

  const HotkeyModifier(this.label);

  /// Human-readable canonical label used in accelerator strings.
  final String label;

  /// Parses common modifier names (case-insensitive), or `null` if unknown.
  static HotkeyModifier? tryParse(String token) {
    return switch (token.trim().toLowerCase()) {
      'ctrl' || 'control' => HotkeyModifier.control,
      'alt' || 'option' => HotkeyModifier.alt,
      'shift' => HotkeyModifier.shift,
      'meta' ||
      'win' ||
      'windows' ||
      'super' ||
      'cmd' ||
      'command' => HotkeyModifier.meta,
      _ => null,
    };
  }
}

/// Primary key of a [HotkeyShortcut].
enum HotkeyKey {
  a('A'),
  b('B'),
  c('C'),
  d('D'),
  e('E'),
  f('F'),
  g('G'),
  h('H'),
  i('I'),
  j('J'),
  k('K'),
  l('L'),
  m('M'),
  n('N'),
  o('O'),
  p('P'),
  q('Q'),
  r('R'),
  s('S'),
  t('T'),
  u('U'),
  v('V'),
  w('W'),
  x('X'),
  y('Y'),
  z('Z'),
  digit0('0'),
  digit1('1'),
  digit2('2'),
  digit3('3'),
  digit4('4'),
  digit5('5'),
  digit6('6'),
  digit7('7'),
  digit8('8'),
  digit9('9'),
  f1('F1'),
  f2('F2'),
  f3('F3'),
  f4('F4'),
  f5('F5'),
  f6('F6'),
  f7('F7'),
  f8('F8'),
  f9('F9'),
  f10('F10'),
  f11('F11'),
  f12('F12'),
  f13('F13'),
  f14('F14'),
  f15('F15'),
  f16('F16'),
  f17('F17'),
  f18('F18'),
  f19('F19'),
  f20('F20'),
  f21('F21'),
  f22('F22'),
  f23('F23'),
  f24('F24'),
  space('Space'),
  enter('Enter'),
  escape('Escape'),
  tab('Tab'),
  backspace('Backspace'),
  delete('Delete'),
  insert('Insert'),
  home('Home'),
  end('End'),
  pageUp('PageUp'),
  pageDown('PageDown'),
  arrowUp('Up'),
  arrowDown('Down'),
  arrowLeft('Left'),
  arrowRight('Right'),
  pause('Pause'),
  printScreen('PrintScreen'),
  capsLock('CapsLock'),
  numLock('NumLock'),
  scrollLock('ScrollLock'),
  minus('Minus'),
  equal('Equal'),
  bracketLeft('BracketLeft'),
  bracketRight('BracketRight'),
  backslash('Backslash'),
  semicolon('Semicolon'),
  quote('Quote'),
  backquote('Backquote'),
  comma('Comma'),
  period('Period'),
  slash('Slash'),
  numpad0('Numpad0'),
  numpad1('Numpad1'),
  numpad2('Numpad2'),
  numpad3('Numpad3'),
  numpad4('Numpad4'),
  numpad5('Numpad5'),
  numpad6('Numpad6'),
  numpad7('Numpad7'),
  numpad8('Numpad8'),
  numpad9('Numpad9'),
  numpadAdd('NumpadAdd'),
  numpadSubtract('NumpadSubtract'),
  numpadMultiply('NumpadMultiply'),
  numpadDivide('NumpadDivide'),
  numpadDecimal('NumpadDecimal');

  const HotkeyKey(this.label);

  /// Human-readable canonical label used in accelerator strings.
  final String label;

  static final Map<String, HotkeyKey> _byToken = _buildTokenMap();

  static Map<String, HotkeyKey> _buildTokenMap() {
    final map = <String, HotkeyKey>{};
    for (final key in values) {
      map[key.name.toLowerCase()] = key;
      map[key.label.toLowerCase()] = key;
    }
    map['return'] = HotkeyKey.enter;
    map['esc'] = HotkeyKey.escape;
    map['del'] = HotkeyKey.delete;
    map['ins'] = HotkeyKey.insert;
    map['pgup'] = HotkeyKey.pageUp;
    map['pgdn'] = HotkeyKey.pageDown;
    map['arrowup'] = HotkeyKey.arrowUp;
    map['arrowdown'] = HotkeyKey.arrowDown;
    map['arrowleft'] = HotkeyKey.arrowLeft;
    map['arrowright'] = HotkeyKey.arrowRight;
    map['-'] = HotkeyKey.minus;
    map['='] = HotkeyKey.equal;
    map['plus'] = HotkeyKey.equal;
    map['['] = HotkeyKey.bracketLeft;
    map['leftbracket'] = HotkeyKey.bracketLeft;
    map[']'] = HotkeyKey.bracketRight;
    map['rightbracket'] = HotkeyKey.bracketRight;
    map['\\'] = HotkeyKey.backslash;
    map[';'] = HotkeyKey.semicolon;
    map["'"] = HotkeyKey.quote;
    map['`'] = HotkeyKey.backquote;
    map['grave'] = HotkeyKey.backquote;
    map[','] = HotkeyKey.comma;
    map['.'] = HotkeyKey.period;
    map['/'] = HotkeyKey.slash;
    for (var i = 0; i <= 9; i++) {
      map['num$i'] = HotkeyKey.values.firstWhere((k) => k.name == 'numpad$i');
    }
    map['numadd'] = HotkeyKey.numpadAdd;
    map['numsub'] = HotkeyKey.numpadSubtract;
    map['nummult'] = HotkeyKey.numpadMultiply;
    map['numdiv'] = HotkeyKey.numpadDivide;
    map['numdec'] = HotkeyKey.numpadDecimal;
    return map;
  }

  /// Parses a key name, label, or common alias (case-insensitive).
  static HotkeyKey? tryParse(String token) =>
      _byToken[token.trim().toLowerCase()];
}

/// How a registered hotkey emits events.
enum HotkeyMode {
  /// Fires once per activation (`DesktopEventType.hotkeyTriggered`),
  /// suited for toggle and action shortcuts.
  trigger,

  /// Fires both press (`DesktopEventType.hotkeyPressed`) and release
  /// (`DesktopEventType.hotkeyReleased`) events, suited for
  /// push-to-talk shortcuts.
  hold,
}

/// A modifier + primary key combination for a system-wide hotkey.
final class HotkeyShortcut {
  const HotkeyShortcut({required this.key, this.modifiers = const {}});

  /// Parses an accelerator string like `'Ctrl+Shift+Space'` or `'F9'`.
  /// Returns `null` if the string is empty, malformed, or contains an unknown
  /// key or modifier.
  static HotkeyShortcut? tryParse(String accelerator) {
    final parts = accelerator
        .split('+')
        .map((part) => part.trim())
        .where((part) => part.isNotEmpty)
        .toList();
    if (parts.isEmpty) return null;

    final modifiers = <HotkeyModifier>{};
    HotkeyKey? key;
    for (final part in parts) {
      final modifier = HotkeyModifier.tryParse(part);
      if (modifier != null) {
        modifiers.add(modifier);
        continue;
      }
      final parsedKey = HotkeyKey.tryParse(part);
      if (parsedKey == null || key != null) {
        return null;
      }
      key = parsedKey;
    }
    if (key == null) return null;
    return HotkeyShortcut(key: key, modifiers: Set.unmodifiable(modifiers));
  }

  factory HotkeyShortcut.fromJson(Map<String, Object?> json) {
    final rawKey = json['key'];
    if (rawKey is! String) {
      throw const FormatException('Missing hotkey key.');
    }
    final parsedKey = HotkeyKey.tryParse(rawKey);
    if (parsedKey == null) {
      throw FormatException('Unknown hotkey key: $rawKey');
    }
    final rawModifiers = json['modifiers'];
    final modifiers = <HotkeyModifier>{};
    if (rawModifiers is List) {
      for (final item in rawModifiers) {
        if (item is! String) {
          throw const FormatException('Invalid hotkey modifier entry.');
        }
        final modifier = HotkeyModifier.tryParse(item);
        if (modifier == null) {
          throw FormatException('Unknown hotkey modifier: $item');
        }
        modifiers.add(modifier);
      }
    } else if (rawModifiers != null) {
      throw const FormatException('Invalid hotkey modifiers list.');
    }
    return HotkeyShortcut(
      key: parsedKey,
      modifiers: Set.unmodifiable(modifiers),
    );
  }

  final HotkeyKey key;
  final Set<HotkeyModifier> modifiers;

  List<HotkeyModifier> get _orderedModifiers => [
    for (final modifier in HotkeyModifier.values)
      if (modifiers.contains(modifier)) modifier,
  ];

  /// Formats this shortcut in canonical `'Ctrl+Alt+Shift+Meta+Key'` order.
  String toAcceleratorString() => [
    for (final modifier in _orderedModifiers) modifier.label,
    key.label,
  ].join('+');

  Map<String, Object?> toJson() => {
    'key': key.name,
    'modifiers': [for (final modifier in _orderedModifiers) modifier.name],
  };

  @override
  bool operator ==(Object other) =>
      other is HotkeyShortcut &&
      other.key == key &&
      setEquals(other.modifiers, modifiers);

  @override
  int get hashCode => Object.hash(key, Object.hashAllUnordered(modifiers));

  @override
  String toString() => 'HotkeyShortcut(${toAcceleratorString()})';
}

/// Identifies and configures one global hotkey registration.
final class HotkeyDefinition {
  const HotkeyDefinition({
    required this.id,
    required this.shortcut,
    this.mode = HotkeyMode.trigger,
  });

  factory HotkeyDefinition.fromJson(Map<String, Object?> json) {
    final id = json['id'];
    if (id is! String || id.trim().isEmpty) {
      throw const FormatException('Missing hotkey id.');
    }
    final rawShortcut = json['shortcut'];
    if (rawShortcut is! Map<String, Object?>) {
      throw const FormatException('Missing hotkey shortcut.');
    }
    final rawMode = json['mode'];
    final mode = switch (rawMode) {
      null => HotkeyMode.trigger,
      String name => HotkeyMode.values.firstWhere(
        (value) => value.name == name,
        orElse: () => throw FormatException('Unknown hotkey mode: $name'),
      ),
      _ => throw const FormatException('Invalid hotkey mode.'),
    };
    return HotkeyDefinition(
      id: id,
      shortcut: HotkeyShortcut.fromJson(rawShortcut),
      mode: mode,
    );
  }

  /// Stable identifier used in events, updates, and conflict reporting.
  final String id;
  final HotkeyShortcut shortcut;
  final HotkeyMode mode;

  Map<String, Object?> toJson() => {
    'id': id,
    'shortcut': shortcut.toJson(),
    'mode': mode.name,
  };

  @override
  bool operator ==(Object other) =>
      other is HotkeyDefinition &&
      other.id == id &&
      other.shortcut == shortcut &&
      other.mode == mode;

  @override
  int get hashCode => Object.hash(id, shortcut, mode);

  @override
  String toString() =>
      'HotkeyDefinition(id: $id, shortcut: ${shortcut.toAcceleratorString()}, mode: ${mode.name})';
}

/// Outcome of registering a global hotkey with the OS or port.
enum HotkeyRegistrationStatus {
  /// The hotkey is active and listening for global input.
  registered,

  /// Another shortcut in this app or another application already owns the
  /// key combination.
  conflict,

  /// Global hotkeys or this key combination are unsupported on the current
  /// platform.
  unsupported,

  /// Registration failed for another platform reason.
  failed,
}

/// Result of attempting to register a [HotkeyDefinition].
final class HotkeyRegistrationResult {
  const HotkeyRegistrationResult({
    required this.id,
    required this.shortcut,
    required this.status,
    this.error,
  });

  final String id;
  final HotkeyShortcut shortcut;
  final HotkeyRegistrationStatus status;
  final String? error;

  bool get isRegistered => status == HotkeyRegistrationStatus.registered;

  bool get isConflict => status == HotkeyRegistrationStatus.conflict;

  @override
  bool operator ==(Object other) =>
      other is HotkeyRegistrationResult &&
      other.id == id &&
      other.shortcut == shortcut &&
      other.status == status &&
      other.error == error;

  @override
  int get hashCode => Object.hash(id, shortcut, status, error);

  @override
  String toString() =>
      'HotkeyRegistrationResult(id: $id, '
      'shortcut: ${shortcut.toAcceleratorString()}, '
      'status: ${status.name}'
      '${error == null ? '' : ', error: $error'})';
}
