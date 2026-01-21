// lib/input_router.dart
import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'actions.dart';
import 'input_bindings.dart';
import 'controller_store.dart';
import 'gamepad_service.dart';

/// Translates controller button presses into logical AppActions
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

  StreamSubscription<String>? _pressSub; // ✅ canonical presses (REAL source)
  VoidCallback? _pressedListener; // (fallback only)

  bool _started = false;

  Future<void> start() async {
    if (_started) return;
    _started = true;

    // Initial load of bindings.
    _refreshBindingsFromStore();

    // ✅ PRIMARY: listen to canonical button presses (X/CIRCLE/DPAD_UP/etc)
    _pressSub = GamepadService.instance.canonicalPresses.listen((canon) {
      _handleRawButton(canon);
    });

    // ✅ FALLBACK (optional): still accept HUD label route if needed
    // This is only here to keep compatibility with any old UI flow.
    _pressedListener = () {
      final label = GamepadService.instance.lastPressed.value;
      if (label == null) return;
      final canonical = _canonicalFromUiLabel(label);
      if (canonical == null) return;
      _handleRawButton(canonical);
    };
    GamepadService.instance.lastPressed.addListener(_pressedListener!);

    // Watch mapping changes in Hive (via ControllerStore.listenable).
    _boxListenable = ControllerStore.instance.listenable(keys: const ['mapping']);
    _storeListener = _refreshBindingsFromStore;
    _boxListenable!.addListener(_storeListener!);
  }

  Future<void> stop() async {
    await _pressSub?.cancel();
    _pressSub = null;

    if (_pressedListener != null) {
      GamepadService.instance.lastPressed.removeListener(_pressedListener!);
      _pressedListener = null;
    }

    if (_boxListenable != null && _storeListener != null) {
      try {
        _boxListenable!.removeListener(_storeListener!);
      } catch (_) {}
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
      _bindings = InputBindings.defaults();
    }
  }

  void _handleRawButton(String canonicalBtn) {
    // normalize casing just in case someone emits lowercase
    final canon = canonicalBtn.trim().toUpperCase();
    final action = _bindings.actionForButton(canon);
    if (action == null) return;

    _actionCtrl.add(action);
    lastAction.value = action;

    if (kDebugMode) {
      // ignore: avoid_print
      print('[InputRouter] $canon -> ${action.storageKey}');
    }
  }

  /// Convert any UI label (PS or Xbox) into our canonical key.
  /// NOTE: This is FALLBACK ONLY now.
  String? _canonicalFromUiLabel(String label) {
    // Best path: reuse your input_bindings mapper if you want.
    // But to keep structure/no extra imports usage, we keep your tolerant parsing.
    final up = label
        .replaceAll('—', '-') // normalize dashes
        .replaceAll('–', '-')
        .replaceAll(RegExp(r'\s+'), ' ')
        .toUpperCase()
        .trim();

    // Xbox letters -> canonical PS-style
    if (up == 'A') return 'X';
    if (up == 'B') return 'CIRCLE';
    if (up == 'X') return 'SQUARE';
    if (up == 'Y') return 'TRIANGLE';

    // Shapes (handle symbols and words)
    if (up.contains('TRIANGLE') || up.contains('△')) return 'TRIANGLE';
    if (up.contains('CIRCLE') || up.contains('○') || up == 'O') return 'CIRCLE';
    if (up.contains('SQUARE') || up.contains('□')) return 'SQUARE';
    if (up.contains('CROSS') || up.contains('×') || up.contains('✕')) return 'X';

    // D-Pad word forms
    if (up.contains('D-PAD UP') || up.contains('DPAD UP') || up == 'UP') {
      return 'DPAD_UP';
    }
    if (up.contains('D-PAD DOWN') || up.contains('DPAD DOWN') || up == 'DOWN') {
      return 'DPAD_DOWN';
    }
    if (up.contains('D-PAD LEFT') || up.contains('DPAD LEFT') || up == 'LEFT') {
      return 'DPAD_LEFT';
    }
    if (up.contains('D-PAD RIGHT') || up.contains('DPAD RIGHT') || up == 'RIGHT') {
      return 'DPAD_RIGHT';
    }

    // D-Pad arrow forms
    if (up.contains('D-PAD ↑') || up.contains('DPAD ↑')) return 'DPAD_UP';
    if (up.contains('D-PAD ↓') || up.contains('DPAD ↓')) return 'DPAD_DOWN';
    if (up.contains('D-PAD ←') || up.contains('DPAD ←')) return 'DPAD_LEFT';
    if (up.contains('D-PAD →') || up.contains('DPAD →')) return 'DPAD_RIGHT';

    // Shoulders / triggers (Xbox labels too)
    if (up.contains('L1') || up == 'LB') return 'L1';
    if (up.contains('R1') || up == 'RB') return 'R1';
    if (up.contains('L2') || up == 'LT') return 'L2';
    if (up.contains('R2') || up == 'RT') return 'R2';

    // Sticks press
    if (up.contains('L3') || up == 'LS') return 'L3';
    if (up.contains('R3') || up == 'RS') return 'R3';

    // System buttons
    if (up.contains('OPTIONS') || up == 'MENU' || up == 'START') return 'OPTIONS';
    if (up.contains('SHARE') || up == 'VIEW' || up == 'SELECT' || up == 'BACK') {
      return 'SHARE';
    }
    if (up == 'PS' || up == 'HOME' || up == 'GUIDE' || up.contains('PS BUTTON')) {
      return 'PS';
    }

    return null;
  }

  /// Programmatic injection (useful for tests)
  void simulateButton(String canonicalBtn) => _handleRawButton(canonicalBtn);

  Future<void> dispose() async {
    await stop();
    await _actionCtrl.close();
  }
}
