// lib/gamepad_service.dart
import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:gamepads/gamepads.dart';

class GamepadService {
  GamepadService._();
  static final GamepadService instance = GamepadService._();

  /// Last pressed PS5-style label (null when idle).
  final ValueNotifier<String?> lastPressed = ValueNotifier<String?>(null);

  /// Last known controller name. UI derives "connected" from (name != null && not empty).
  /// We keep it sticky while connected, and clear it when watchdog sees no pads.
  final ValueNotifier<String?> connectedName = ValueNotifier<String?>(null);

  /// Last time we saw any event (can be used by UI if needed).
  final ValueNotifier<DateTime> lastEventAt =
      ValueNotifier<DateTime>(DateTime.fromMillisecondsSinceEpoch(0));

  StreamSubscription<GamepadEvent>? _sub;
  Timer? _watchdog; // polls device list to keep connectedName accurate

  bool _started = false;
  bool _starting = false;
  Duration _backoff = const Duration(milliseconds: 400);

  // ----- Debounce / Edge-detect state -----
  final Map<String, bool> _isDown = {};        // per key pressed state
  final Map<String, double> _lastVal = {};     // per key last analog value
  DateTime _lastUiEmit = DateTime.fromMillisecondsSinceEpoch(0);

  // Hysteresis for analog/trigger inputs
  static const double _pressThreshold   = 0.58; // must exceed to count as pressed
  static const double _releaseThreshold = 0.40; // must go below to release
  static const Duration _minUiInterval  = Duration(milliseconds: 120); // rate limit

  Future<void> start() async {
    if (_started || _starting) return;
    _starting = true;
    await _listenSafely();
    _startWatchdog();
    _starting = false;
    _started = true;
  }

  Future<void> _listenSafely() async {
    await _sub?.cancel();
    try {
      _sub = Gamepads.events.listen(
        (event) {
          lastEventAt.value = DateTime.now();

          // Sticky name when first event arrives.
          if (connectedName.value == null || connectedName.value!.isEmpty) {
            Gamepads.list().then((pads) {
              if (pads.isNotEmpty && pads.first.name.isNotEmpty) {
                connectedName.value = pads.first.name;
              } else {
                connectedName.value = 'Controller ${event.gamepadId}';
              }
            }).catchError((_) {
              connectedName.value = 'Controller ${event.gamepadId}';
            });
          }

          // Normalize the incoming key/type/value
          final rawKey = (event.key ?? '').trim();
          final key = _normalizeKey(rawKey); // <- our robust normalizer
          final typeStr = event.type.toString().toLowerCase();
          final v = (event.value ?? 0.0).clamp(0.0, 1.0);

          final isButtonLike = typeStr.contains('button') || typeStr.contains('key');
          final isTriggerLike = _looksLikeTrigger(key); // treat triggers like buttons with hysteresis

          // Ignore axes/noise for "press" UI feedback
          if (!isButtonLike && !isTriggerLike) return;

          // Edge detection with hysteresis:
          final wasDown = _isDown[key] ?? false;

          bool nowDown;
          if (isTriggerLike) {
            if (!wasDown) {
              nowDown = v >= _pressThreshold;
            } else {
              nowDown = v >= _releaseThreshold;
            }
          } else {
            nowDown = v > 0.5;
          }

          _lastVal[key] = v;
          _isDown[key] = nowDown;

          // Rising edge -> emit
          if (!wasDown && nowDown) {
            final now = DateTime.now();
            if (now.difference(_lastUiEmit) >= _minUiInterval) {
              _lastUiEmit = now;
              _emitPress(key);
            }
          }
        },
        onError: (err, st) async {
          await _sub?.cancel();
          _sub = null;
          _backoff *= 2;
          if (_backoff > const Duration(seconds: 3)) _backoff = const Duration(seconds: 3);
          Future.delayed(_backoff, _listenSafely);
        },
        cancelOnError: false,
      );

      _backoff = const Duration(milliseconds: 400);
    } catch (_) {
      Future.delayed(_backoff, _listenSafely);
    }
  }

  void _startWatchdog() {
    _watchdog?.cancel();
    _watchdog = Timer.periodic(const Duration(seconds: 2), (_) async {
      try {
        final pads = await Gamepads.list();
        if (pads.isNotEmpty) {
          final name = pads.first.name;
          if (name.isNotEmpty) {
            if (connectedName.value != name) {
              connectedName.value = name; // connected
            }
          } else {
            if (connectedName.value == null || connectedName.value!.isEmpty) {
              connectedName.value = 'Controller ${pads.first.id}';
            }
          }
        } else {
          if (connectedName.value != null) {
            connectedName.value = null; // disconnected
          }
        }
      } catch (_) {
        // keep current state; event stream/backoff will try to recover
      }
    });
  }

  void _emitPress(String key) {
    final label = _mapToPs5(key); // <- PS-style label (e.g., "△ (Triangle)")
    lastPressed.value = label;

    // brief flash
    Future.delayed(const Duration(milliseconds: 300), () {
      if (lastPressed.value == label) {
        lastPressed.value = null;
      }
    });
  }

  // ------------------ NORMALIZATION ------------------
  //
  // Many drivers report face buttons as generic numbers or odd names:
  // - "Button 0/1/2/3", "BUTTON_0/1/2/3"
  // - "BUTTON_SOUTH/EAST/WEST/NORTH" (standard gamepad layout)
  // - Xbox style: A/B/X/Y
  // We map all of these to canonical PS-style keys:
  //   X, CIRCLE, SQUARE, TRIANGLE, L1, R1, L2, R2, etc.
  //
  String _normalizeKey(String raw) {
    var s = raw.toUpperCase().replaceAll(' ', '').replaceAll('-', '_');

    // Common aliases to unify
    if (s == 'BUTTONSOUTH' || s == 'BUTTON_SOUTH') s = 'X';
    if (s == 'BUTTONEAST'  || s == 'BUTTON_EAST')  s = 'CIRCLE';
    if (s == 'BUTTONWEST'  || s == 'BUTTON_WEST')  s = 'SQUARE';
    if (s == 'BUTTONNORTH' || s == 'BUTTON_NORTH') s = 'TRIANGLE';

    // Xbox letters -> PS canonical
    if (s == 'A') s = 'X';
    if (s == 'B') s = 'CIRCLE';
    if (s == 'X') s = 'SQUARE';
    if (s == 'Y') s = 'TRIANGLE';

    // Some drivers report "BUTTON0/1/2/3" or "BUTTON_0/1/2/3" or "BUTTON 0"
    // We'll map **0=X, 1=CIRCLE, 2=SQUARE, 3=TRIANGLE** (most common order).
    // If your driver differs, just swap these lines.
    if (s.startsWith('BUTTON')) {
      final digits = RegExp(r'(\d+)').allMatches(s).map((m) => m.group(1)).toList();
      if (digits.isNotEmpty) {
        switch (digits.first) {
          case '0': return 'SQUARE';
          case '1': return 'X';
          case '2': return 'CIRCLE';
          case '3': return 'TRIANGLE';
        }
      }
    }

    // Shoulders
    if (s == 'LB' || s == 'L1' || s == 'LEFT_SHOULDER' || s == 'LEFTSHOULDER') return 'L1';
    if (s == 'RB' || s == 'R1' || s == 'RIGHT_SHOULDER' || s == 'RIGHTSHOULDER') return 'R1';

    // Triggers (analog; we treat as buttons with hysteresis)
    if (s == 'LT' || s == 'L2' || s == 'LEFT_TRIGGER'  || s == 'LEFTTRIGGER'  || s == 'Z')  return 'L2';
    if (s == 'RT' || s == 'R2' || s == 'RIGHT_TRIGGER' || s == 'RIGHTTRIGGER' || s == 'RZ') return 'R2';

    // Sticks pressed
    if (s == 'LS' || s == 'L3' || s == 'LEFT_THUMB'  || s == 'LEFTTHUMB')  return 'L3';
    if (s == 'RS' || s == 'R3' || s == 'RIGHT_THUMB' || s == 'RIGHTTHUMB') return 'R3';

    // D-Pad
    if (s == 'DPAD_UP'   || s == 'DPADUP')    return 'DPAD_UP';
    if (s == 'DPAD_DOWN' || s == 'DPADDOWN')  return 'DPAD_DOWN';
    if (s == 'DPAD_LEFT' || s == 'DPADLEFT')  return 'DPAD_LEFT';
    if (s == 'DPAD_RIGHT'|| s == 'DPADRIGHT') return 'DPAD_RIGHT';

    // System / meta
    if (s == 'BACK' || s == 'SHARE' || s == 'SELECT') return 'SHARE';
    if (s == 'START' || s == 'OPTIONS') return 'OPTIONS';
    if (s == 'GUIDE' || s == 'PS' || s == 'HOME') return 'PS';

    // Already canonical?
    const canonical = {
      'X','CIRCLE','SQUARE','TRIANGLE','L1','R1','L2','R2','L3','R3',
      'DPAD_UP','DPAD_DOWN','DPAD_LEFT','DPAD_RIGHT','SHARE','OPTIONS','PS'
    };
    if (canonical.contains(s)) return s;

    // Fallback to the raw (uppercased) string
    return s.isEmpty ? 'BUTTON' : s;
  }

  bool _looksLikeTrigger(String normKey) {
    return normKey == 'L2' || normKey == 'R2';
  }

  // Convert canonical key to nice PS-style label shown in UI
  String _mapToPs5(String normKey) {
    switch (normKey) {
      case 'X':         return '× (Cross)';
      case 'CIRCLE':    return '○ (Circle)';
      case 'SQUARE':    return '□ (Square)';
      case 'TRIANGLE':  return '△ (Triangle)';
      case 'L1':        return 'L1';
      case 'R1':        return 'R1';
      case 'L2':        return 'L2';
      case 'R2':        return 'R2';
      case 'L3':        return 'L3';
      case 'R3':        return 'R3';
      case 'DPAD_UP':   return 'D-Pad Up';
      case 'DPAD_DOWN': return 'D-Pad Down';
      case 'DPAD_LEFT': return 'D-Pad Left';
      case 'DPAD_RIGHT':return 'D-Pad Right';
      case 'SHARE':     return 'Share';
      case 'OPTIONS':   return 'Options';
      case 'PS':        return 'PS';
      default:          return normKey;
    }
  }

  Future<void> dispose() async {
    await _sub?.cancel();
    _sub = null;
    _watchdog?.cancel();
    _watchdog = null;
    _started = false;
    _starting = false;
    _isDown.clear();
    _lastVal.clear();
  }
}
