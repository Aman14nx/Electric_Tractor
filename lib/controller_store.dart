// lib/controller_store.dart
import 'package:flutter/foundation.dart'; // ValueListenable
import 'package:hive_flutter/hive_flutter.dart';

import 'actions.dart';
import 'input_bindings.dart';

/// --- Button label <-> canonical mapping helpers ---
/// Canonical tokens we store internally:
/// X, CIRCLE, SQUARE, TRIANGLE, L1, R1, L2, R2, L3, R3,
/// SHARE, OPTIONS, TOUCHPAD, PS, DPAD_UP/DOWN/LEFT/RIGHT.
String? psLabelToCanonical(String label) {
  if (label.isEmpty) return null;

  // Preserve arrows (↑ ↓ ← →) but normalize spacing and case
  final raw = label.trim();
  final up = raw
      .replaceAll('—', '-') // em-dash -> hyphen
      .replaceAll('–', '-') // en-dash -> hyphen
      .replaceAll(RegExp(r'\s+'), ' ')
      .toUpperCase()
      .trim();

  // Face
  if (up == 'X' || up == '✕' || up == 'CROSS' || up == '✕ CROSS') return 'X';
  if (up == 'O' || up == '○' || up == 'CIRCLE' || up == '○ CIRCLE') return 'CIRCLE';
  if (up == '□' || up == 'SQUARE' || up == '□ SQUARE') return 'SQUARE';
  if (up == '△' || up == 'TRIANGLE' || up == '△ TRIANGLE') return 'TRIANGLE';

  // Shoulders / triggers
  if (up == 'L1' || up == 'LB') return 'L1';
  if (up == 'R1' || up == 'RB') return 'R1';
  if (up == 'L2' || up == 'LT') return 'L2';
  if (up == 'R2' || up == 'RT') return 'R2';

  // Stick presses
  if (up == 'L3') return 'L3';
  if (up == 'R3') return 'R3';

  // System
  if (up == 'SHARE' || up == 'VIEW' || up == 'SELECT') return 'SHARE';
  if (up == 'OPTIONS' || up == 'MENU' || up == 'START') return 'OPTIONS';
  if (up == 'TOUCHPAD' || up == 'TOUCH PAD' || up == 'TOUCH-PAD') return 'TOUCHPAD';
  if (up == 'PS' || up == 'HOME' || up == 'GUIDE' || up == 'PS BUTTON') return 'PS';

  // D-Pad words
  if (up == 'UP' || up == 'DPAD UP' || up == 'D-PAD UP' || up == 'POV UP' || up == 'HAT UP') return 'DPAD_UP';
  if (up == 'DOWN' || up == 'DPAD DOWN' || up == 'D-PAD DOWN' || up == 'POV DOWN' || up == 'HAT DOWN') return 'DPAD_DOWN';
  if (up == 'LEFT' || up == 'DPAD LEFT' || up == 'D-PAD LEFT' || up == 'POV LEFT' || up == 'HAT LEFT') return 'DPAD_LEFT';
  if (up == 'RIGHT' || up == 'DPAD RIGHT' || up == 'D-PAD RIGHT' || up == 'POV RIGHT' || up == 'HAT RIGHT') return 'DPAD_RIGHT';

  // D-Pad arrow labels (from Configure sheet)
  if (up == 'D-PAD ↑' || up == 'DPAD ↑') return 'DPAD_UP';
  if (up == 'D-PAD ↓' || up == 'DPAD ↓') return 'DPAD_DOWN';
  if (up == 'D-PAD ←' || up == 'DPAD ←') return 'DPAD_LEFT';
  if (up == 'D-PAD →' || up == 'DPAD →') return 'DPAD_RIGHT';

  // Already-canonical fallback
  final upper = raw.toUpperCase();
  const known = {
    'X','CIRCLE','SQUARE','TRIANGLE',
    'L1','R1','L2','R2','L3','R3',
    'SHARE','OPTIONS','TOUCHPAD','PS',
    'DPAD_UP','DPAD_DOWN','DPAD_LEFT','DPAD_RIGHT',
  };
  return known.contains(upper) ? upper : null;
}

String canonicalToPsLabel(String canonical) {
  switch (canonical.trim().toUpperCase()) {
    case 'X': return '✕ Cross';
    case 'CIRCLE': return '○ Circle';
    case 'SQUARE': return '□ Square';
    case 'TRIANGLE': return '△ Triangle';
    case 'L1': return 'L1';
    case 'R1': return 'R1';
    case 'L2': return 'L2';
    case 'R2': return 'R2';
    case 'L3': return 'L3';
    case 'R3': return 'R3';
    case 'SHARE': return 'Share';
    case 'OPTIONS': return 'Options';
    case 'TOUCHPAD': return 'Touchpad';
    case 'PS': return 'PS';
    case 'DPAD_UP': return 'D-Pad ↑';
    case 'DPAD_DOWN': return 'D-Pad ↓';
    case 'DPAD_LEFT': return 'D-Pad ←';
    case 'DPAD_RIGHT': return 'D-Pad →';
    default: return canonical.toUpperCase();
  }
}

/// Keys used in the Hive 'controller' box.
class _CK {
  static const profile   = 'profile';      // String (e.g., 'PS5 (DualSense)')
  static const flavor    = 'flavor';       // String: 'auto' | 'psLike' | 'xboxLike' | 'logitechLike'
  static const invertY   = 'invertY';      // bool
  static const deadzone  = 'deadzone';     // double (0.0..0.3)
  static const connected = 'connected';    // bool

  /// We store a map of { AppAction.storageKey : canonicalButton }.
  /// Example: {'ESTOP_TOGGLE':'X', 'MODE_TOGGLE':'CIRCLE', ...}
  static const mapping   = 'mapping';      // Map<String,String>
}

/// Singleton store for controller preferences and bindings.
class ControllerStore {
  ControllerStore._();
  static final ControllerStore instance = ControllerStore._();

  Box<dynamic>? _maybeBox;

  // Cache the last known non-empty *storage* mapping to auto-restore if wiped.
  // Storage form: { 'ESTOP_TOGGLE': 'X', ... }
  Map<String, String> _lastNonEmptyStorage = const {};

  /// Call this once in main() after Hive.initFlutter().
  Future<void> init() async {
    if (_maybeBox == null || !_maybeBox!.isOpen) {
      _maybeBox = await Hive.openBox<dynamic>('controller');
    }
    final box = _maybeBox!;

    // Seed defaults if missing
    if (!box.containsKey(_CK.profile))   { await box.put(_CK.profile,   'PS5 (DualSense)'); }
    if (!box.containsKey(_CK.invertY))   { await box.put(_CK.invertY,   true); }
    if (!box.containsKey(_CK.deadzone))  { await box.put(_CK.deadzone,  0.08); }
    if (!box.containsKey(_CK.connected)) { await box.put(_CK.connected, false); }
    if (!box.containsKey(_CK.mapping))   {
      await box.put(_CK.mapping, <String, String>{}); // start empty
    }

    // Lightweight migration: coerce any legacy labels to canonical
    try {
      final current = _getStorageMap();
      if (current.isNotEmpty) {
        bool changed = false;
        final migrated = <String, String>{};
        current.forEach((k, v) {
          final canon = psLabelToCanonical(v) ?? v.toUpperCase();
          if (canon != v) changed = true;
          migrated[k.toUpperCase()] = canon;
        });
        if (changed) {
          _debug('Migrating ${current.length} mapping entries to canonical form.');
          await box.put(_CK.mapping, migrated);
        }
      }
    } catch (e) {
      _debug('Migration skipped due to error: $e');
    }

    _lastNonEmptyStorage = _getStorageMap();

    // Guard against accidental wipes of mapping
    box.watch(key: _CK.mapping).listen((evt) async {
      try {
        final val = evt.value;
        if (val is Map && val.isEmpty) {
          if (_lastNonEmptyStorage.isNotEmpty) {
            _debug('Detected empty mapping write; restoring ${_lastNonEmptyStorage.length} bindings.');
            await box.put(_CK.mapping, Map<String, String>.from(_lastNonEmptyStorage));
          } else {
            _debug('Empty mapping written, but no previous non-empty cache to restore.');
          }
        } else if (val is Map) {
          final normalized = val.map((k, v) => MapEntry(k.toString(), v.toString()));
          _lastNonEmptyStorage = Map<String, String>.from(normalized);
          _debug('Mapping updated. Count=${_lastNonEmptyStorage.length}');
        } else {
          _debug('Non-map value written to mapping; ignoring.');
        }
      } catch (e) {
        _debug('Error in mapping watch: $e');
      }
    });
  }

  Box<dynamic> get _box {
    final b = _maybeBox ?? (Hive.isBoxOpen('controller') ? Hive.box<dynamic>('controller') : null);
    if (b == null) {
      throw StateError(
        "Hive box 'controller' is not open. "
        "Call await ControllerStore.instance.init() after Hive.initFlutter().",
      );
    }
    return b;
  }

  // ===== Convenience getters =====
  String get profile   => getProfile();
  String get flavorRaw => getFlavorRaw();
  bool   get invertY   => getInvertY();
  double get deadzone  => getDeadzone();
  bool   get connected => isConnected();

  /// For backward-compat with current UI (label map).
  /// Returns label map like {'E-STOP': '✕ Cross', ...}
  Map<String, String> get mapping => getMapping();

  // ---------- Profile ----------
  String getProfile({String fallback = 'PS5 (DualSense)'}) {
    return _box.get(_CK.profile, defaultValue: fallback) as String;
  }

  Future<void> setProfile(String value) async {
    await _box.put(_CK.profile, value);
  }

    // ---------- Controller flavor (auto/ps/xbox/logitech) ----------
  /// Stored as a string so this file doesn't depend on GamepadService.
  /// Expected values: 'auto', 'psLike', 'xboxLike', 'logitechLike'.
  String getFlavorRaw({String fallback = 'auto'}) {
    final v = _box.get(_CK.flavor);
    if (v is String && v.trim().isNotEmpty) return v.trim();
    return fallback;
  }

  Future<void> setFlavorRaw(String value) async {
    final normalized = value.trim();
    await _box.put(_CK.flavor, normalized.isEmpty ? 'auto' : normalized);
  }

// ---------- Invert Y ----------
  bool getInvertY({bool fallback = false}) {
    final v = _box.get(_CK.invertY);
    if (v is bool) return v;
    return fallback;
  }

  Future<void> setInvertY(bool value) async {
    await _box.put(_CK.invertY, value);
  }

  // ---------- Deadzone ----------
  double getDeadzone({double fallback = 0.08}) {
    final v = _box.get(_CK.deadzone);
    if (v is double) return v;
    if (v is int) return v.toDouble(); // backward compatibility
    if (v is num) return v.toDouble();
    return fallback;
  }

  Future<void> setDeadzone(double value) async {
    await _box.put(_CK.deadzone, value);
  }

  // ---------- Connected (UI preference only) ----------
  bool isConnected({bool fallback = false}) {
    final v = _box.get(_CK.connected);
    if (v is bool) return v;
    return fallback;
  }

  Future<void> setConnected(bool value) async {
    await _box.put(_CK.connected, value);
  }

  // ============================================================
  // ========== Bindings / Mapping (buttons -> actions) =========
  // ============================================================

  /// Get the current bindings (storage form).
  /// Returns canonical map like {'ESTOP_TOGGLE':'X', ...}.
  /// If empty, return sane defaults from InputBindings.
  Map<String, String> getBindings() {
    final byKey = _getStorageMap();
    if (byKey.isEmpty) {
      return InputBindings.defaults().toStorageMap();
    }
    return byKey;
  }

  /// Replace all bindings (storage form).
  Future<void> setBindings(Map<String, String> bindings) async {
    await _setStorageMap(bindings);
  }

  // --------- Backward-compat API (UI labels) ----------

  /// Returns the mapping as a label map for UI, e.g. {'E-STOP': '✕ Cross'}
  Map<String, String> getMapping() {
    final byKey = _getStorageMap();
    final byLabel = AppActions.storageToLabels(byKey); // {'E-STOP':'X', ...}
    final out = <String, String>{};
    byLabel.forEach((label, canonicalBtn) {
      out[label] = canonicalToPsLabel(canonicalBtn); // pretty label
    });
    return out;
  }

  /// Replace the whole mapping from label map like {'E-STOP':'✕ Cross', ...}
  /// By default, we IGNORE empty maps to protect user bindings from accidental wipes.
  Future<void> setMapping(Map<String, String> labelMap, {bool allowEmpty = false}) async {
    final cleaned = <String, String>{};
    labelMap.forEach((label, psBtn) {
      final act = AppActions.fromLabel(label);
      final canon = psLabelToCanonical(psBtn);
      if (act != null && canon != null && psBtn.trim().isNotEmpty) {
        cleaned[act.storageKey] = canon;   // store as canonical
      }
    });

    if (cleaned.isEmpty && !allowEmpty) {
      _debug('setMapping called with empty/invalid map — ignored (allowEmpty=false).');
      return;
    }
    await _setStorageMap(cleaned);
  }

  /// Upsert a single binding by *label* (UI style):
  ///   keyLabel = 'E-STOP', valueLabel = '✕ Cross'
  Future<void> setMappingEntry(String keyLabel, String valueLabel) async {
    final act = AppActions.fromLabel(keyLabel);
    final canon = psLabelToCanonical(valueLabel);
    if (act == null || canon == null) return;

    final m = _getStorageMap();
    m[act.storageKey] = canon;
    await _setStorageMap(m);
  }

  /// Remove a single binding if present (label form).
  Future<void> removeMappingEntry(String keyLabel) async {
    final act = AppActions.fromLabel(keyLabel);
    if (act == null) return;
    final m = _getStorageMap();
    if (m.remove(act.storageKey) != null) {
      await _setStorageMap(m);
    }
  }

  // ---------- Utilities ----------

  /// Reset everything (useful for dev).
  Future<void> clearAll() async {
    await _box.delete(_CK.profile);
    await _box.delete(_CK.invertY);
    await _box.delete(_CK.deadzone);
    await _box.delete(_CK.connected);
    await _box.delete(_CK.mapping);
    _lastNonEmptyStorage = const {};
  }

  /// Listen to changes for specific keys (optional, if you want reactive UI).
  /// Example: ControllerStore.instance.listenable(keys: [_CK.invertY]).addListener(...)
  ///
  /// Return a raw-typed ValueListenable<Box> to match callers that expect it.
  ValueListenable<Box> listenable({List<String>? keys}) {
    return _box.listenable(keys: keys) as ValueListenable<Box>;
  }

  // ===== Internal helpers for storage map =====

  Map<String, String> _getStorageMap() {
    final raw = _box.get(_CK.mapping, defaultValue: const <String, String>{});
    if (raw is Map) {
      final normalized = raw.map((k, v) => MapEntry(k.toString(), v.toString()));
      return Map<String, String>.from(normalized);
    }
    return <String, String>{};
  }

  Future<void> _setStorageMap(Map<String, String> byKey) async {
    // Normalize and enforce canonical uppercase on buttons
    final normalized = <String, String>{};
    byKey.forEach((k, v) {
      if (k.trim().isEmpty || v.trim().isEmpty) return;
      final canon = psLabelToCanonical(v) ?? v.trim().toUpperCase();
      normalized[k.trim().toUpperCase()] = canon;
    });

    await _box.put(_CK.mapping, normalized);
    if (normalized.isNotEmpty) {
      _lastNonEmptyStorage = Map<String, String>.from(normalized);
    }
  }

  void _debug(String msg) {
    // ignore: avoid_print
    print('[ControllerStore] $msg');
  }
}
