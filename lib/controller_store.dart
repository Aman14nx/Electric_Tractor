// lib/controller_store.dart
import 'package:flutter/foundation.dart';   // ValueListenable
import 'package:hive_flutter/hive_flutter.dart';

/// Keys used in the Hive 'controller' box.
class _CK {
  static const profile   = 'profile';      // String (e.g., 'PS5 (DualSense)')
  static const invertY   = 'invertY';      // bool
  static const deadzone  = 'deadzone';     // double (0.0..0.3)
  static const connected = 'connected';    // bool
  static const mapping   = 'mapping';      // Map<String,String>
}

/// Singleton store for controller preferences and bindings.
/// Backed by Hive box named 'controller' (opened via init()).
class ControllerStore {
  ControllerStore._();
  static final ControllerStore instance = ControllerStore._();

  Box<dynamic>? _maybeBox;

  // Cache the last known non-empty mapping to auto-restore if something wipes it.
  Map<String, String> _lastNonEmptyMapping = const {};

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
    if (!box.containsKey(_CK.mapping))   { await box.put(_CK.mapping,   <String, String>{}); }

    // Initialize cache and start a watch dog that prevents accidental wipes.
    _lastNonEmptyMapping = getMapping();
    // If we started empty, cache stays {} until the user sets something.

    // Watch for external writes to the mapping key. If someone writes an empty map,
    // we auto-restore the last non-empty map to protect user bindings.
    box.watch(key: _CK.mapping).listen((evt) async {
      try {
        final val = evt.value;
        if (val is Map && val.isEmpty) {
          if (_lastNonEmptyMapping.isNotEmpty) {
            // Auto-restore
            _debug('Detected empty mapping write; restoring ${_lastNonEmptyMapping.length} bindings.');
            await box.put(_CK.mapping, Map<String, String>.from(_lastNonEmptyMapping));
          } else {
            _debug('Empty mapping written, but no previous non-empty cache to restore.');
          }
        } else if (val is Map) {
          // Update cache with normalized non-empty map
          final normalized = val.map((k, v) => MapEntry(k.toString(), v.toString()));
          _lastNonEmptyMapping = Map<String, String>.from(normalized);
          _debug('Mapping updated. Count=${_lastNonEmptyMapping.length}');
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

  // ===== Optional convenience getters =====
  String get profile => getProfile();
  bool   get invertY => getInvertY();
  double get deadzone => getDeadzone();
  bool   get connected => isConnected();
  Map<String, String> get mapping => getMapping();

  // ---------- Profile ----------
  String getProfile({String fallback = 'PS5 (DualSense)'}) {
    return _box.get(_CK.profile, defaultValue: fallback) as String;
  }

  Future<void> setProfile(String value) async {
    await _box.put(_CK.profile, value);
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

  // ---------- Mapping (button/axis -> action) ----------
  /// Returns the entire mapping (immutable copy).
  Map<String, String> getMapping() {
    final raw = _box.get(_CK.mapping, defaultValue: const <String, String>{});
    if (raw is Map) {
      final normalized = raw.map((k, v) => MapEntry(k.toString(), v.toString()));
      return Map<String, String>.from(normalized);
    }
    return <String, String>{};
  }

  /// Replace the whole mapping.
  /// By default, we IGNORE empty maps to protect user bindings from accidental wipes.
  Future<void> setMapping(Map<String, String> map, {bool allowEmpty = false}) async {
    if (map.isEmpty && !allowEmpty) {
      _debug('setMapping called with empty map — ignored (allowEmpty=false).');
      return;
    }
    final normalized = Map<String, String>.from(map);
    await _box.put(_CK.mapping, normalized);
    if (normalized.isNotEmpty) {
      _lastNonEmptyMapping = Map<String, String>.from(normalized);
    }
  }

  /// Upsert a single binding: e.g., setMappingEntry('R1', 'Preset +')
  Future<void> setMappingEntry(String key, String value) async {
    final m = getMapping();
    m[key] = value;
    await _box.put(_CK.mapping, m);
    _lastNonEmptyMapping = Map<String, String>.from(m);
  }

  /// Remove a single binding if present.
  Future<void> removeMappingEntry(String key) async {
    final m = getMapping();
    if (m.remove(key) != null) {
      await _box.put(_CK.mapping, m);
      _lastNonEmptyMapping = Map<String, String>.from(m);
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
    _lastNonEmptyMapping = const {};
  }

  /// Listen to changes for specific keys (optional, if you want reactive UI).
  /// Example: ControllerStore.instance.listenable(keys: [_CK.invertY]).addListener(...)
  ValueListenable<Box> listenable({List<String>? keys}) {
    return _box.listenable(keys: keys);
  }

  void _debug(String msg) {
    // Toggle this off/on as you like:
    // ignore: avoid_print
    print('[ControllerStore] $msg');
  }
}
