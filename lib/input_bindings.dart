// lib/input_bindings.dart
import 'actions.dart';

/// Canonical controller button names used across the app.
/// GamepadService should emit these exact strings on its `canonicalPresses` stream.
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
  static const String ps      = 'PS'; // optional but supported

  // D-Pad
  static const String dpadUp    = 'DPAD_UP';
  static const String dpadDown  = 'DPAD_DOWN';
  static const String dpadLeft  = 'DPAD_LEFT';
  static const String dpadRight = 'DPAD_RIGHT';

  /// Set of all allowed canonical names (used to validate).
  static const Set<String> all = {
    cross, circle, square, triangle,
    l1, r1, l2, r2, l3, r3, share, options, ps,
    dpadUp, dpadDown, dpadLeft, dpadRight,
  };
}

/// Map PS5-style pretty labels ⇄ our canonical strings.
String? psLabelToCanonical(String label) {
  if (label.trim().isEmpty) return null;

  // We keep arrow characters because UI shows them; just normalize case/spacing/hyphens.
  final t = label.trim();
  final up = t
      .replaceAll('—', '-') // em-dash -> hyphen
      .replaceAll('–', '-') // en-dash -> hyphen
      .replaceAll(RegExp(r'\s+'), ' ')
      .toUpperCase()
      .trim();

  switch (up) {
    // Face buttons (including pretty forms)
    case 'X':
    case '✕':
    case 'CROSS':
    case '✕ CROSS':
      return CanonicalBtn.cross;

    case 'O':
    case '○':
    case 'CIRCLE':
    case '○ CIRCLE':
      return CanonicalBtn.circle;

    case '□':
    case 'SQUARE':
    case '□ SQUARE':
      return CanonicalBtn.square;

    case '△':
    case 'TRIANGLE':
    case '△ TRIANGLE':
      return CanonicalBtn.triangle;

    // Shoulders (include Xbox LB/RB synonyms)
    case 'L1':
    case 'LB':
      return CanonicalBtn.l1;

    case 'R1':
    case 'RB':
      return CanonicalBtn.r1;

    // Triggers (include Xbox LT/RT synonyms)
    case 'L2':
    case 'LT':
      return CanonicalBtn.l2;

    case 'R2':
    case 'RT':
      return CanonicalBtn.r2;

    // Sticks press
    case 'L3':
      return CanonicalBtn.l3;
    case 'R3':
      return CanonicalBtn.r3;

    // System
    case 'SHARE':
    case 'VIEW':   // Xbox "View"
      return CanonicalBtn.share;

    case 'OPTIONS':
    case 'MENU':   // Xbox "Menu"
    case 'START':
      return CanonicalBtn.options;

    case 'PS':
    case 'HOME':
    case 'GUIDE':
      return CanonicalBtn.ps;

    // D-Pad / POV hats — word forms
    case 'UP':
    case 'DPAD UP':
    case 'D-PAD UP':
    case 'POV UP':
    case 'HAT UP':
      return CanonicalBtn.dpadUp;

    case 'DOWN':
    case 'DPAD DOWN':
    case 'D-PAD DOWN':
    case 'POV DOWN':
    case 'HAT DOWN':
      return CanonicalBtn.dpadDown;

    case 'LEFT':
    case 'DPAD LEFT':
    case 'D-PAD LEFT':
    case 'POV LEFT':
    case 'HAT LEFT':
      return CanonicalBtn.dpadLeft;

    case 'RIGHT':
    case 'DPAD RIGHT':
    case 'D-PAD RIGHT':
    case 'POV RIGHT':
    case 'HAT RIGHT':
      return CanonicalBtn.dpadRight;

    // D-Pad / POV hats — arrow-label forms used in Configure UI
    case 'D-PAD ↑':
    case 'DPAD ↑':
      return CanonicalBtn.dpadUp;
    case 'D-PAD ↓':
    case 'DPAD ↓':
      return CanonicalBtn.dpadDown;
    case 'D-PAD ←':
    case 'DPAD ←':
      return CanonicalBtn.dpadLeft;
    case 'D-PAD →':
    case 'DPAD →':
      return CanonicalBtn.dpadRight;

    default:
      return null;
  }
}

String canonicalToPsLabel(String canonical) {
  switch (canonical.toUpperCase()) {
    case CanonicalBtn.cross:    return '✕ Cross';
    case CanonicalBtn.circle:   return '○ Circle';
    case CanonicalBtn.square:   return '□ Square';
    case CanonicalBtn.triangle: return '△ Triangle';
    case CanonicalBtn.l1:       return 'L1';
    case CanonicalBtn.r1:       return 'R1';
    case CanonicalBtn.l2:       return 'L2';
    case CanonicalBtn.r2:       return 'R2';
    case CanonicalBtn.l3:       return 'L3';
    case CanonicalBtn.r3:       return 'R3';
    case CanonicalBtn.share:    return 'Share';
    case CanonicalBtn.options:  return 'Options';
    case CanonicalBtn.ps:       return 'PS';
    case CanonicalBtn.dpadUp:    return 'D-Pad ↑';
    case CanonicalBtn.dpadDown:  return 'D-Pad ↓';
    case CanonicalBtn.dpadLeft:  return 'D-Pad ←';
    case CanonicalBtn.dpadRight: return 'D-Pad →';
    default: return canonical.toUpperCase();
  }
}

/// Normalize any incoming label/canonical string to a *valid canonical* value.
/// Tries: (1) direct hit in CanonicalBtn.all, (2) psLabelToCanonical, (3) a few misc aliases.
String? _normalizeToCanonical(String raw) {
  if (raw.trim().isEmpty) return null;
  final up = raw.trim().toUpperCase();

  // Already canonical?
  if (CanonicalBtn.all.contains(up)) return up;

  // Convert from pretty/alias to canonical.
  final viaLabel = psLabelToCanonical(raw);
  if (viaLabel != null) return viaLabel;

  // Extra tolerant aliases sometimes seen from device names/OS:
  switch (up) {
    case 'DPAD-UP': return CanonicalBtn.dpadUp;
    case 'DPAD-DOWN': return CanonicalBtn.dpadDown;
    case 'DPAD-LEFT': return CanonicalBtn.dpadLeft;
    case 'DPAD-RIGHT': return CanonicalBtn.dpadRight;
    case 'BACK': return CanonicalBtn.share;
  }

  return null;
}

/// Strongly-typed mapping from logical actions → canonical buttons.
/// (Storage uses AppAction.storageKey → canonical button string.)
class InputBindings {
  final Map<AppAction, String> _map;

  InputBindings._(this._map);

  factory InputBindings.empty() => InputBindings._(<AppAction, String>{});

  /// A sensible default (adjust as you like).
  factory InputBindings.defaults() {
    return InputBindings._({
      // Safety / global
      AppAction.estopToggle:  CanonicalBtn.cross,   // ✕
      AppAction.modeToggle:   CanonicalBtn.circle,  // ○

      // Speed / presets
      AppAction.throttlePlus:  CanonicalBtn.r2,
      AppAction.throttleMinus: CanonicalBtn.l2,
      AppAction.presetPlus:    CanonicalBtn.r1,
      AppAction.presetMinus:   CanonicalBtn.l1,

      // Link mock (can be anything you prefer)
      AppAction.boostLink:    CanonicalBtn.triangle,
      AppAction.dropLink:     CanonicalBtn.square,

      // Camera
      AppAction.cameraAnglePlus:  CanonicalBtn.dpadUp,
      AppAction.cameraAngleMinus: CanonicalBtn.dpadDown,
      AppAction.flipCamera:       CanonicalBtn.r3,   // now that L3/R3 are supported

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
      final canon = _normalizeToCanonical(btnRaw);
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
      final canon = _normalizeToCanonical(canonicalBtn);
      if (canon != null) {
        out[act.storageKey] = canon;
      }
    });
    return out;
  }

  /// Look up which action is bound to the given canonical button.
  AppAction? actionForButton(String canonicalBtn) {
    final canon = _normalizeToCanonical(canonicalBtn);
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
    final canon = _normalizeToCanonical(canonicalBtn);
    if (canon == null) return this; // ignore invalid input
    final m = Map<AppAction, String>.from(_map);
    m[action] = canon;
    return InputBindings._(m);
  }
}
