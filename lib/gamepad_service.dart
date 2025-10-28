// lib/gamepad_service.dart
import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:gamepads/gamepads.dart';

class GamepadService {
  GamepadService._();
  static final GamepadService instance = GamepadService._();

  /// Last pressed PS5-style label (null when idle).
  final ValueNotifier<String?> lastPressed = ValueNotifier<String?>(null);

  /// Last known controller name. We keep it sticky (don’t clear on transient errors).
  final ValueNotifier<String?> connectedName = ValueNotifier<String?>(null);

  /// Last time we saw any event (can be used by UI if needed).
  final ValueNotifier<DateTime> lastEventAt =
      ValueNotifier<DateTime>(DateTime.fromMillisecondsSinceEpoch(0));

  StreamSubscription<GamepadEvent>? _sub;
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
    _starting = false;
    _started = true;
  }

  Future<void> _listenSafely() async {
    await _sub?.cancel();
    try {
      _sub = Gamepads.events.listen(
        (event) {
          lastEventAt.value = DateTime.now();

          // Sticky name: set it once, don’t keep flipping back to null on glitches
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
          final key = _normalizeKey(rawKey);
          final typeStr = event.type.toString().toLowerCase();
          final v = (event.value ?? 0.0).clamp(0.0, 1.0);

          final isButtonLike = typeStr.contains('button') || typeStr.contains('key');
          final isTriggerLike = _looksLikeTrigger(key); // treat triggers like buttons with hysteresis

          // If it's not a button or trigger, ignore (axes/right stick noise etc.)
          if (!isButtonLike && !isTriggerLike) return;

          // Edge detection with hysteresis:
          final wasDown = _isDown[key] ?? false;
          final lastV = _lastVal[key] ?? 0.0;

          bool nowDown;
          if (isTriggerLike) {
            // analog -> pressed when crossing pressThreshold upwards
            if (!wasDown) {
              nowDown = v >= _pressThreshold;
            } else {
              // remain down until value drops below release threshold
              nowDown = v >= _releaseThreshold;
            }
          } else {
            // buttons are usually digital; treat >0.5 as pressed
            if (!wasDown) {
              nowDown = v > 0.5;
            } else {
              nowDown = v > 0.5;
            }
          }

          _lastVal[key] = v;
          _isDown[key] = nowDown;

          // Only emit on the rising edge (transition false -> true)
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

  void _emitPress(String key) {
    final label = _mapToPs5(key);
    lastPressed.value = label;

    // brief flash
    Future.delayed(const Duration(milliseconds: 300), () {
      if (lastPressed.value == label) {
        lastPressed.value = null;
      }
    });
  }

  // Map plugin-reported keys to a stable canonical key for dedupe/hysteresis
  String _normalizeKey(String raw) {
    final s = raw.toUpperCase();
    switch (s) {
      // Face buttons / cardinal
      case 'A':
      case 'CROSS':
      case 'BUTTON_SOUTH':
        return 'X';
      case 'B':
      case 'CIRCLE':
      case 'BUTTON_EAST':
        return 'CIRCLE';
      case 'X':
      case 'SQUARE':
      case 'BUTTON_WEST':
        return 'SQUARE';
      case 'Y':
      case 'TRIANGLE':
      case 'BUTTON_NORTH':
        return 'TRIANGLE';

      // Shoulders
      case 'LB':
      case 'L1':
      case 'LEFT_SHOULDER':
        return 'L1';
      case 'RB':
      case 'R1':
      case 'RIGHT_SHOULDER':
        return 'R1';

      // Triggers (analog -> treated with hysteresis)
      case 'LT':
      case 'L2':
      case 'LEFT_TRIGGER':
      case 'Z':   // some drivers report LT on Z axis
        return 'L2';
      case 'RT':
      case 'R2':
      case 'RIGHT_TRIGGER':
      case 'RZ':  // some drivers report RT on RZ axis
        return 'R2';

      // Sticks pressed
      case 'LS':
      case 'L3':
      case 'LEFT_THUMB':
        return 'L3';
      case 'RS':
      case 'R3':
      case 'RIGHT_THUMB':
        return 'R3';

      // D-Pad
      case 'DPAD_UP':
        return 'DPAD_UP';
      case 'DPAD_DOWN':
        return 'DPAD_DOWN';
      case 'DPAD_LEFT':
        return 'DPAD_LEFT';
      case 'DPAD_RIGHT':
        return 'DPAD_RIGHT';

      // System / meta
      case 'BACK':
      case 'SHARE':
      case 'SELECT':
        return 'SHARE';
      case 'START':
      case 'OPTIONS':
        return 'OPTIONS';
      case 'GUIDE':
      case 'PS':
      case 'HOME':
        return 'PS';

      default:
        return s.isEmpty ? 'BUTTON' : s;
    }
  }

  bool _looksLikeTrigger(String normKey) {
    return normKey == 'L2' || normKey == 'R2';
  }

  String _mapToPs5(String normKey) {
    switch (normKey) {
      case 'X': return 'X (Cross)';
      case 'CIRCLE': return '○ (Circle)';
      case 'SQUARE': return '□ (Square)';
      case 'TRIANGLE': return '△ (Triangle)';
      case 'L1': return 'L1';
      case 'R1': return 'R1';
      case 'L2': return 'L2';
      case 'R2': return 'R2';
      case 'L3': return 'L3';
      case 'R3': return 'R3';
      case 'DPAD_UP': return 'D-Pad Up';
      case 'DPAD_DOWN': return 'D-Pad Down';
      case 'DPAD_LEFT': return 'D-Pad Left';
      case 'DPAD_RIGHT': return 'D-Pad Right';
      case 'SHARE': return 'Share';
      case 'OPTIONS': return 'Options';
      case 'PS': return 'PS';
      default: return normKey;
    }
  }

  Future<void> dispose() async {
    await _sub?.cancel();
    _sub = null;
    _started = false;
    _starting = false;
    _isDown.clear();
    _lastVal.clear();
  }
}
