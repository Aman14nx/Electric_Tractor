// lib/input_router.dart
import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'actions.dart';
import 'input_bindings.dart';
import 'controller_store.dart';
import 'gamepad_service.dart';

/// Translates raw controller button presses into logical AppActions
/// using the user's saved bindings.
class InputRouter {
  InputRouter._();
  static final InputRouter instance = InputRouter._();

  final _actionCtrl = StreamController<AppAction>.broadcast();
  Stream<AppAction> get onAction => _actionCtrl.stream;

  /// For UI to show the latest logical action.
  final ValueNotifier<AppAction?> lastAction = ValueNotifier<AppAction?>(null);

  /// Cached bindings (canonical buttons).
  InputBindings _bindings = InputBindings.defaults();

  // Subscriptions/listeners
  ValueListenable<Box>? _boxListenable;
  VoidCallback? _storeListener;
  VoidCallback? _pressedListener;

  bool _started = false;

  Future<void> start() async {
    if (_started) return;
    _started = true;

    // Initial load of bindings.
    _refreshBindingsFromStore();

    // 1) Listen to PS-style UI labels from GamepadService and convert to canonical button.
    _pressedListener = () {
      final label = GamepadService.instance.lastPressed.value;
      if (label == null) return;
      final canonical = _canonicalFromUiLabel(label);
      if (canonical == null) return;
      _handleRawButton(canonical);
    };
    GamepadService.instance.lastPressed.addListener(_pressedListener!);

    // 2) Watch mapping changes in Hive (via ControllerStore.listenable).
    _boxListenable = ControllerStore.instance.listenable(keys: const ['mapping']);
    _storeListener = _refreshBindingsFromStore;
    _boxListenable!.addListener(_storeListener!);
  }

  Future<void> stop() async {
    if (_pressedListener != null) {
      GamepadService.instance.lastPressed.removeListener(_pressedListener!);
      _pressedListener = null;
    }

    if (_boxListenable != null && _storeListener != null) {
      try {
        _boxListenable!.removeListener(_storeListener!);
      } catch (_) {
        // ignore if already detached
      }
      _boxListenable = null;
      _storeListener = null;
    }

    _started = false;
  }

  // ---- Internals ----

  void _refreshBindingsFromStore() {
    try {
      final bindings = ControllerStore.instance.getBindings();
      _bindings = InputBindings.fromStorageMap(bindings);
      // ignore: avoid_print
      print('[InputRouter] Bindings refreshed: ${_bindings.asMap.length}');
    } catch (e) {
      // ignore: avoid_print
      print('[InputRouter] Failed to refresh bindings: $e');
    }
  }

  void _handleRawButton(String canonicalBtn) {
    final action = _bindings.actionForButton(canonicalBtn);
    if (action == null) return;
    _actionCtrl.add(action);
    lastAction.value = action;
  }

  /// Convert PS-style label (e.g., '× (Cross)', '○ (Circle)', 'D-Pad Up')
  /// into our canonical key ('X', 'CIRCLE', 'DPAD_UP', ...).
  String? _canonicalFromUiLabel(String label) {
    final s = label.toUpperCase();

    // Shapes (handle symbols and words)
    if (s.contains('TRIANGLE') || s.contains('△')) return 'TRIANGLE';
    if (s.contains('CIRCLE')   || s.contains('○')) return 'CIRCLE';
    if (s.contains('SQUARE')   || s.contains('□')) return 'SQUARE';
    if (s.contains('CROSS')    || s.contains('×') || s.contains('X')) return 'X';

    // D-Pad
    if (s.contains('D-PAD UP')    || s.contains('DPAD UP'))    return 'DPAD_UP';
    if (s.contains('D-PAD DOWN')  || s.contains('DPAD DOWN'))  return 'DPAD_DOWN';
    if (s.contains('D-PAD LEFT')  || s.contains('DPAD LEFT'))  return 'DPAD_LEFT';
    if (s.contains('D-PAD RIGHT') || s.contains('DPAD RIGHT')) return 'DPAD_RIGHT';

    // Shoulders / triggers
    if (s.contains('L1')) return 'L1';
    if (s.contains('R1')) return 'R1';
    if (s.contains('L2')) return 'L2';
    if (s.contains('R2')) return 'R2';

    // Otherwise we don’t care (PS/Share/Options/L3/R3) for now
    return null;
  }

  /// Programmatic injection (useful for tests)
  void simulateButton(String canonicalBtn) => _handleRawButton(canonicalBtn);

  Future<void> dispose() async {
    await stop();
    await _actionCtrl.close();
  }
}
