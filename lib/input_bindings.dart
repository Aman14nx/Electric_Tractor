// lib/input_bindings.dart
import 'actions.dart';

/// Canonical controller button names used across the app.
/// These are the strings that InputRouter expects to work with.
class CanonicalBtn {
  // Face buttons (PS-style names but neutral/ASCII)
  static const String cross    = 'X';
  static const String circle   = 'CIRCLE';
  static const String square   = 'SQUARE';
  static const String triangle = 'TRIANGLE';

  // Shoulders / triggers / sticks / system
  static const String l1 = 'L1';
  static const String r1 = 'R1';
  static const String l2 = 'L2';
  static const String r2 = 'R2';
  static const String l3 = 'L3';
  static const String r3 = 'R3';

  static const String share   = 'SHARE';
  static const String options = 'OPTIONS';
  static const String touchpad = 'TOUCHPAD';
  static const String ps      = 'PS';

  // D-Pad
  static const String dpadUp    = 'DPAD_UP';
  static const String dpadDown  = 'DPAD_DOWN';
  static const String dpadLeft  = 'DPAD_LEFT';
  static const String dpadRight = 'DPAD_RIGHT';

  /// Set of all allowed canonical names (used to validate).
  static const Set<String> all = {
    cross, circle, square, triangle,
    l1, r1, l2, r2, l3, r3,
    share, options, touchpad, ps,
    dpadUp, dpadDown, dpadLeft, dpadRight,
  };
}

/// Normalize any incoming string to a *valid canonical* value.
/// Supports:
/// 1) already canonical (X, CIRCLE, DPAD_UP...)
/// 2) some tolerant aliases (LB/RB, LT/RT, UP/DOWN, DPAD ↑)
String? normalizeToCanonical(String raw) {
  if (raw.trim().isEmpty) return null;

  final t = raw.trim();
  final up = t
      .replaceAll('—', '-') // normalize dashes
      .replaceAll('–', '-')
      .replaceAll(RegExp(r'\s+'), ' ')
      .toUpperCase()
      .trim();

  // Already canonical?
  if (CanonicalBtn.all.contains(up)) return up;

  // Face buttons / symbols
  if (up == 'X' || up == '✕' || up.contains('CROSS') || up.contains('✕')) return CanonicalBtn.cross;
  if (up == 'O' || up == '○' || up.contains('CIRCLE')) return CanonicalBtn.circle;
  if (up == '□' || up.contains('SQUARE')) return CanonicalBtn.square;
  if (up == '△' || up.contains('TRIANGLE')) return CanonicalBtn.triangle;

  // Shoulders / triggers (Xbox aliases)
  if (up == 'LB' || up == 'L1') return CanonicalBtn.l1;
  if (up == 'RB' || up == 'R1') return CanonicalBtn.r1;
  if (up == 'LT' || up == 'L2') return CanonicalBtn.l2;
  if (up == 'RT' || up == 'R2') return CanonicalBtn.r2;

  // Stick presses
  if (up == 'L3') return CanonicalBtn.l3;
  if (up == 'R3') return CanonicalBtn.r3;

  // System
  if (up == 'SHARE' || up == 'VIEW' || up == 'SELECT') return CanonicalBtn.share;
  if (up == 'OPTIONS' || up == 'MENU' || up == 'START') return CanonicalBtn.options;
  if (up == 'TOUCHPAD' || up == 'TOUCH PAD' || up == 'TOUCH-PAD') return CanonicalBtn.touchpad;
  if (up == 'PS' || up == 'HOME' || up == 'GUIDE' || up.contains('PS BUTTON')) return CanonicalBtn.ps;

  // D-Pad (word forms)
  if (up == 'UP' || up == 'DPAD UP' || up == 'D-PAD UP' || up == 'POV UP' || up == 'HAT UP') return CanonicalBtn.dpadUp;
  if (up == 'DOWN' || up == 'DPAD DOWN' || up == 'D-PAD DOWN' || up == 'POV DOWN' || up == 'HAT DOWN') return CanonicalBtn.dpadDown;
  if (up == 'LEFT' || up == 'DPAD LEFT' || up == 'D-PAD LEFT' || up == 'POV LEFT' || up == 'HAT LEFT') return CanonicalBtn.dpadLeft;
  if (up == 'RIGHT' || up == 'DPAD RIGHT' || up == 'D-PAD RIGHT' || up == 'POV RIGHT' || up == 'HAT RIGHT') return CanonicalBtn.dpadRight;

  // D-Pad arrow UI forms
  if (up == 'D-PAD ↑' || up == 'DPAD ↑' || up == 'DPAD-UP') return CanonicalBtn.dpadUp;
  if (up == 'D-PAD ↓' || up == 'DPAD ↓' || up == 'DPAD-DOWN') return CanonicalBtn.dpadDown;
  if (up == 'D-PAD ←' || up == 'DPAD ←' || up == 'DPAD-LEFT') return CanonicalBtn.dpadLeft;
  if (up == 'D-PAD →' || up == 'DPAD →' || up == 'DPAD-RIGHT') return CanonicalBtn.dpadRight;

  // Extra tolerant aliases seen sometimes
  if (up == 'BACK') return CanonicalBtn.share;

  return null;
}

/// Strongly-typed mapping from logical actions → canonical buttons.
/// Storage uses AppAction.storageKey → canonical button string.
class InputBindings {
  final Map<AppAction, String> _map;

  InputBindings._(this._map);

  factory InputBindings.empty() => InputBindings._(<AppAction, String>{});

  /// A sensible default (adjust as you like).
  factory InputBindings.defaults() {
    return InputBindings._({
      // Safety / global
      AppAction.estopToggle:  CanonicalBtn.cross,
      AppAction.modeToggle:   CanonicalBtn.circle,

      // Speed / presets
      AppAction.throttlePlus:  CanonicalBtn.r2,
      AppAction.throttleMinus: CanonicalBtn.l2,
      AppAction.presetPlus:    CanonicalBtn.r1,
      AppAction.presetMinus:   CanonicalBtn.l1,

      // Link mock
      AppAction.boostLink:    CanonicalBtn.triangle,
      AppAction.dropLink:     CanonicalBtn.square,

      // Camera
      AppAction.cameraAnglePlus:  CanonicalBtn.dpadUp,
      AppAction.cameraAngleMinus: CanonicalBtn.dpadDown,
      AppAction.flipCamera:       CanonicalBtn.r3,

      // Servo (via D-Pad)
      AppAction.servoUp:    CanonicalBtn.dpadUp,
      AppAction.servoDown:  CanonicalBtn.dpadDown,
      AppAction.servoLeft:  CanonicalBtn.dpadLeft,
      AppAction.servoRight: CanonicalBtn.dpadRight,
    });
  }

  /// Build from storage map: { 'ESTOP_TOGGLE': 'X', ... }
  factory InputBindings.fromStorageMap(Map<String, String> byKey) {
    final out = <AppAction, String>{};
    byKey.forEach((storageKey, btnRaw) {
      final act = AppActions.fromStorageKey(storageKey);
      final canon = normalizeToCanonical(btnRaw);
      if (act != null && canon != null && CanonicalBtn.all.contains(canon)) {
        out[act] = canon;
      }
    });
    return InputBindings._(out);
  }

  /// Convert to storage map (AppAction.storageKey → canonical).
  Map<String, String> toStorageMap() {
    final out = <String, String>{};
    _map.forEach((act, canonicalBtn) {
      final canon = normalizeToCanonical(canonicalBtn);
      if (canon != null) out[act.storageKey] = canon;
    });
    return out;
  }

  /// Look up which action is bound to the given canonical button.
  AppAction? actionForButton(String canonicalBtn) {
    final canon = normalizeToCanonical(canonicalBtn);
    if (canon == null) return null;

    for (final e in _map.entries) {
      if (e.value == canon) return e.key;
    }
    return null;
  }

  /// Expose as a plain map if you need to inspect it.
  Map<AppAction, String> get asMap => Map.unmodifiable(_map);

  /// Replace/insert a single binding.
  InputBindings copyWithEntry(AppAction action, String canonicalBtn) {
    final canon = normalizeToCanonical(canonicalBtn);
    if (canon == null) return this;
    final m = Map<AppAction, String>.from(_map);
    m[action] = canon;
    return InputBindings._(m);
  }
}
