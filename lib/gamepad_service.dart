// lib/gamepad_service.dart
import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:gamepads/gamepads.dart';

class GamepadService {
  GamepadService._();
  static final GamepadService instance = GamepadService._();

  // ===== UI-facing state =====

  /// Last pressed label for UI (e.g., "△ (Triangle)"); null when idle.
  final ValueNotifier<String?> lastPressed = ValueNotifier<String?>(null);

  /// Last known controller name. UI derives "connected" from (name != null && not empty).
  final ValueNotifier<String?> connectedName = ValueNotifier<String?>(null);

  /// Last time we saw any event (can be used by UI if needed).
  final ValueNotifier<DateTime> lastEventAt =
      ValueNotifier<DateTime>(DateTime.fromMillisecondsSinceEpoch(0));

  /// Analog stick notifiers (normalized to [-1.0, +1.0]).
  final ValueNotifier<double> leftX  = ValueNotifier<double>(0.0);
  final ValueNotifier<double> leftY  = ValueNotifier<double>(0.0);
  final ValueNotifier<double> rightX = ValueNotifier<double>(0.0);
  final ValueNotifier<double> rightY = ValueNotifier<double>(0.0);

  /// Optional trigger analogs (normalized to [0.0, 1.0]) if the OS reports them as axes.
  final ValueNotifier<double> l2Analog = ValueNotifier<double>(0.0);
  final ValueNotifier<double> r2Analog = ValueNotifier<double>(0.0);

  // ===== Router-facing stream (canonical button presses) =====

  /// Canonical button press stream (e.g., 'X', 'CIRCLE', 'R2', 'DPAD_UP').
  final _pressCtrl = StreamController<String>.broadcast();

  /// InputRouter listens to this to map raw presses → AppAction.
  Stream<String> get canonicalPresses => _pressCtrl.stream;

  /// Back-compat for earlier draft that expected `lastPressedStream`:
  Stream<String?> get lastPressedStream => _pressCtrl.stream;

  // ===== Internals =====
  StreamSubscription<GamepadEvent>? _sub;
  Timer? _watchdog; // polls device list to keep connectedName accurate

  bool _started = false;
  bool _starting = false;
  Duration _backoff = const Duration(milliseconds: 400);

  // Debounce / Edge-detect state
  final Map<String, bool> _isDown = {};    // per key pressed state
  final Map<String, double> _lastVal = {}; // per key last analog value (0..1 for button-like)
  DateTime _lastUiEmit = DateTime.fromMillisecondsSinceEpoch(0);

  // Hysteresis & rate limiting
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

          final rawKey  = (event.key ?? '').trim();
          final typeStr = event.type.toString().toLowerCase();
          final vRaw    = (event.value ?? 0.0);

          // --------- AXIS HANDLING (sticks + sometimes triggers) ---------
          final isAxisLike = typeStr.contains('axis') || typeStr.contains('stick');
          if (isAxisLike) {
            final axisKey = _normalizeAxis(rawKey); // LEFT_X / LEFT_Y / RIGHT_X / RIGHT_Y / L2 / R2 (axes)
            final double vAxis = vRaw.clamp(-1.0, 1.0);

            switch (axisKey) {
              case 'LEFT_X':  leftX.value  = vAxis; break;
              case 'LEFT_Y':  leftY.value  = vAxis; break;
              case 'RIGHT_X': rightX.value = vAxis; break;
              case 'RIGHT_Y': rightY.value = vAxis; break;

              // Some drivers report triggers as axes (Z/RZ or similar). Normalize to [0..1].
              case 'L2':
                final v01 = _toUnitInterval(vAxis);
                l2Analog.value = v01;
                _handleTriggerEdge('L2', v01);
                break;
              case 'R2':
                final v01 = _toUnitInterval(vAxis);
                r2Analog.value = v01;
                _handleTriggerEdge('R2', v01);
                break;
            }
            return; // axis handled; do not fall through to button logic
          }

          // --------- BUTTON / KEY / (trigger-as-button) HANDLING ---------
          final key = _normalizeKey(rawKey); // canonical PS-style key for buttons
          final isButtonLike  = typeStr.contains('button') || typeStr.contains('key');
          final isTriggerLike = _looksLikeTrigger(key); // treat triggers like buttons with hysteresis

          if (!isButtonLike && !isTriggerLike) {
            return;
          }

          final v = vRaw.clamp(0.0, 1.0);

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
              _emitPress(key); // canonical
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

  void _emitPress(String canonicalKey) {
    // 1) Emit canonical for the router
    _pressCtrl.add(canonicalKey);

    // 2) Update UI label for the HUD
    final label = _mapToPs5(canonicalKey);
    lastPressed.value = label;

    // brief flash
    Future.delayed(const Duration(milliseconds: 300), () {
      if (lastPressed.value == label) {
        lastPressed.value = null;
      }
    });
  }

  // ------------------ NORMALIZATION ------------------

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
    // We'll map **0=SQUARE, 1=X, 2=CIRCLE, 3=TRIANGLE** (common order).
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

    // Fallback
    return s.isEmpty ? 'BUTTON' : s;
  }

  /// AXIS normalizer to canonical names:
  /// LEFT_X, LEFT_Y, RIGHT_X, RIGHT_Y, and (when reported as axes) L2/R2.
  String _normalizeAxis(String raw) {
    var s = raw.toUpperCase().replaceAll(' ', '').replaceAll('-', '_');

    // Left stick
    if (s == 'LX' || s == 'LEFTX' || s == 'LEFT_X' || s == 'AXIS_X' || s == 'X') return 'LEFT_X';
    if (s == 'LY' || s == 'LEFTY' || s == 'LEFT_Y' || s == 'AXIS_Y' || s == 'Y') return 'LEFT_Y';

    // Right stick
    if (s == 'RX' || s == 'RIGHTX' || s == 'RIGHT_X' || s == 'AXIS_RX' || s == 'Z')  {
      return 'RIGHT_X';
    }
    if (s == 'RY' || s == 'RIGHTY' || s == 'RIGHT_Y' || s == 'AXIS_RY' || s == 'W') {
      return 'RIGHT_Y';
    }

    // Triggers as axes
    if (s == 'LTRIGGER' || s == 'LEFTTRIGGER' || s == 'L2' || s == 'AXIS_Z')   return 'L2';
    if (s == 'RTRIGGER' || s == 'RIGHTTRIGGER' || s == 'R2' || s == 'AXIS_RZ') return 'R2';

    // Default: treat as left stick X
    return 'LEFT_X';
  }

  bool _looksLikeTrigger(String normKey) => normKey == 'L2' || normKey == 'R2';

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

  /// Handle trigger axes (0..1) with the same hysteresis used for button-like events.
  void _handleTriggerEdge(String key, double v01) {
    final wasDown = _isDown[key] ?? false;
    bool nowDown;
    if (!wasDown) {
      nowDown = v01 >= _pressThreshold;
    } else {
      nowDown = v01 >= _releaseThreshold;
    }
    _lastVal[key] = v01;
    _isDown[key]  = nowDown;

    if (!wasDown && nowDown) {
      final now = DateTime.now();
      if (now.difference(_lastUiEmit) >= _minUiInterval) {
        _lastUiEmit = now;
        _emitPress(key);
      }
    }
  }

  /// Map [-1..+1] -> [0..1] for triggers reported as axes.
  double _toUnitInterval(double vAxis) {
    if (vAxis < 0) {
      return ((vAxis + 1.0) / 2.0).clamp(0.0, 1.0);
    }
    return vAxis.clamp(0.0, 1.0);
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
    await _pressCtrl.close();
  }
}
