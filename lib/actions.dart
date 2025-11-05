// lib/actions.dart

/// All high-level actions your UI can perform, independent of which
/// physical button triggers them. These are the *logical* actions
/// that InputRouter will emit and main.dart will handle.
enum AppAction {
  // Safety / global
  estopToggle,
  modeToggle,

  // Speed (throttle nudges)
  throttlePlus,
  throttleMinus,

  // Presets
  presetPlus,
  presetMinus,

  // Link (mock)
  boostLink,
  dropLink,

  // Camera
  cameraAnglePlus,
  cameraAngleMinus,
  flipCamera,

  // Servo (via D-Pad)
  servoUp,
  servoDown,
  servoLeft,
  servoRight,
}

/// Readable labels for UI / setup. These match your ControllerSetup list.
extension AppActionLabel on AppAction {
  String get label {
    switch (this) {
      // Safety / global
      case AppAction.estopToggle:     return 'E-STOP';
      case AppAction.modeToggle:      return 'Mode Toggle';

      // Speed
      case AppAction.throttlePlus:    return 'Throttle +';
      case AppAction.throttleMinus:   return 'Throttle −';

      // Presets
      case AppAction.presetPlus:      return 'Preset +';
      case AppAction.presetMinus:     return 'Preset −';

      // Link (mock)
      case AppAction.boostLink:       return 'Boost Link';
      case AppAction.dropLink:        return 'Drop Link';

      // Camera
      case AppAction.cameraAnglePlus: return 'Camera Angle +';
      case AppAction.cameraAngleMinus:return 'Camera Angle −';
      case AppAction.flipCamera:      return 'Flip Camera';

      // Servo
      case AppAction.servoUp:         return 'Servo ↑';
      case AppAction.servoDown:       return 'Servo ↓';
      case AppAction.servoLeft:       return 'Servo ←';
      case AppAction.servoRight:      return 'Servo →';
    }
  }

  /// Compact stable key for storage (safer than enum index).
  String get storageKey {
    switch (this) {
      case AppAction.estopToggle:     return 'ESTOP_TOGGLE';
      case AppAction.modeToggle:      return 'MODE_TOGGLE';
      case AppAction.throttlePlus:    return 'THROTTLE_PLUS';
      case AppAction.throttleMinus:   return 'THROTTLE_MINUS';
      case AppAction.presetPlus:      return 'PRESET_PLUS';
      case AppAction.presetMinus:     return 'PRESET_MINUS';
      case AppAction.boostLink:       return 'BOOST_LINK';
      case AppAction.dropLink:        return 'DROP_LINK';
      case AppAction.cameraAnglePlus: return 'CAMERA_ANGLE_PLUS';
      case AppAction.cameraAngleMinus:return 'CAMERA_ANGLE_MINUS';
      case AppAction.flipCamera:      return 'FLIP_CAMERA';
      case AppAction.servoUp:         return 'SERVO_UP';
      case AppAction.servoDown:       return 'SERVO_DOWN';
      case AppAction.servoLeft:       return 'SERVO_LEFT';
      case AppAction.servoRight:      return 'SERVO_RIGHT';
    }
  }

  /// Some actions are toggles (stateful) vs momentary (pulses).
  bool get isToggleLike {
    switch (this) {
      case AppAction.estopToggle:
      case AppAction.modeToggle:
      case AppAction.flipCamera:
        return true;
      default:
        return false;
    }
  }
}

/// Utilities for converting strings <-> actions.
class AppActions {
  AppActions._();

  /// All actions in a sensible UI order (matches your setup sheet).
  static const List<AppAction> ordered = [
    // Safety / global
    AppAction.estopToggle,
    AppAction.modeToggle,

    // Speed
    AppAction.throttlePlus,
    AppAction.throttleMinus,

    // Presets
    AppAction.presetPlus,
    AppAction.presetMinus,

    // Link
    AppAction.boostLink,
    AppAction.dropLink,

    // Camera
    AppAction.cameraAnglePlus,
    AppAction.cameraAngleMinus,
    AppAction.flipCamera,

    // Servo
    AppAction.servoUp,
    AppAction.servoDown,
    AppAction.servoLeft,
    AppAction.servoRight,
  ];

  /// Look up by *display label* (as shown in the setup UI).
  static AppAction? fromLabel(String s) {
    final t = s.trim();
    for (final a in AppAction.values) {
      if (a.label == t) return a;
    }
    return null;
  }

  /// Look up by *storage key* (stable string saved to Hive).
  static AppAction? fromStorageKey(String s) {
    final t = s.trim().toUpperCase();
    for (final a in AppAction.values) {
      if (a.storageKey == t) return a;
    }
    return null;
  }

  /// Convert a label map to storage map.
  /// Example in:  {'E-STOP': '✕ Cross'}
  /// Example out: {'ESTOP_TOGGLE': '✕ Cross'}
  static Map<String, String> labelsToStorage(Map<String, String> byLabel) {
    final out = <String, String>{};
    byLabel.forEach((label, binding) {
      final act = fromLabel(label);
      if (act != null && binding.trim().isNotEmpty) {
        out[act.storageKey] = binding.trim();
      }
    });
    return out;
  }

  /// Convert a storage map to label map.
  /// Example in:  {'ESTOP_TOGGLE': '✕ Cross'}
  /// Example out: {'E-STOP': '✕ Cross'}
  static Map<String, String> storageToLabels(Map<String, String> byKey) {
    final out = <String, String>{};
    byKey.forEach((key, binding) {
      final act = fromStorageKey(key);
      if (act != null && binding.trim().isNotEmpty) {
        out[act.label] = binding.trim();
      }
    });
    return out;
  }
}
