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

/// Readable labels for UI / setup.
extension AppActionLabel on AppAction {
  String get label {
    switch (this) {
      // Safety / global
      case AppAction.estopToggle:
        return 'E-STOP';
      case AppAction.modeToggle:
        return 'Mode Toggle';

      // Speed
      case AppAction.throttlePlus:
        return 'Throttle +';
      case AppAction.throttleMinus:
        return 'Throttle −';

      // Presets
      case AppAction.presetPlus:
        return 'Preset +';
      case AppAction.presetMinus:
        return 'Preset −';

      // Link (mock)
      case AppAction.boostLink:
        return 'Boost Link';
      case AppAction.dropLink:
        return 'Drop Link';

      // Camera
      case AppAction.cameraAnglePlus:
        return 'Camera Angle +';
      case AppAction.cameraAngleMinus:
        return 'Camera Angle −';
      case AppAction.flipCamera:
        return 'Flip Camera';

      // Servo
      case AppAction.servoUp:
        return 'Servo ↑';
      case AppAction.servoDown:
        return 'Servo ↓';
      case AppAction.servoLeft:
        return 'Servo ←';
      case AppAction.servoRight:
        return 'Servo →';
    }
  }

  /// Compact stable key for storage (safer than enum index).
  String get storageKey {
    switch (this) {
      case AppAction.estopToggle:
        return 'ESTOP_TOGGLE';
      case AppAction.modeToggle:
        return 'MODE_TOGGLE';

      case AppAction.throttlePlus:
        return 'THROTTLE_PLUS';
      case AppAction.throttleMinus:
        return 'THROTTLE_MINUS';

      case AppAction.presetPlus:
        return 'PRESET_PLUS';
      case AppAction.presetMinus:
        return 'PRESET_MINUS';

      case AppAction.boostLink:
        return 'BOOST_LINK';
      case AppAction.dropLink:
        return 'DROP_LINK';

      case AppAction.cameraAnglePlus:
        return 'CAMERA_ANGLE_PLUS';
      case AppAction.cameraAngleMinus:
        return 'CAMERA_ANGLE_MINUS';
      case AppAction.flipCamera:
        return 'FLIP_CAMERA';

      case AppAction.servoUp:
        return 'SERVO_UP';
      case AppAction.servoDown:
        return 'SERVO_DOWN';
      case AppAction.servoLeft:
        return 'SERVO_LEFT';
      case AppAction.servoRight:
        return 'SERVO_RIGHT';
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

  /// All actions in a sensible UI order (matches setup UI).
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

  static String _norm(String s) {
    // Normalize whitespace + different minus signs
    return s
        .replaceAll('—', '-')
        .replaceAll('–', '-')
        .replaceAll('−', '-') // math minus
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim()
        .toUpperCase();
  }

  /// Look up by *display label* (as shown in the setup UI).
  static AppAction? fromLabel(String s) {
    final t = _norm(s);
    for (final a in AppAction.values) {
      if (_norm(a.label) == t) return a;
    }
    return null;
  }

  /// Look up by *storage key* (stable string saved to Hive).
  ///
  /// Also supports old formats:
  /// - enum names like "estopToggle"
  /// - enum toString like "AppAction.estopToggle"
  static AppAction? fromStorageKey(String s) {
    final raw = s.trim();

    // Case 1: exact storageKey match (preferred)
    final t = raw.toUpperCase();
    for (final a in AppAction.values) {
      if (a.storageKey == t) return a;
    }

    // Case 2: "AppAction.estopToggle" -> "estopToggle"
    final dotIdx = raw.lastIndexOf('.');
    final maybeName = (dotIdx >= 0) ? raw.substring(dotIdx + 1) : raw;

    // Case 3: enum name match
    for (final a in AppAction.values) {
      if (a.name.toLowerCase() == maybeName.toLowerCase()) return a;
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
      final b = binding.trim();
      if (act != null && b.isNotEmpty) {
        out[act.storageKey] = b;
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
      final b = binding.trim();
      if (act != null && b.isNotEmpty) {
        out[act.label] = b;
      }
    });
    return out;
  }
}
