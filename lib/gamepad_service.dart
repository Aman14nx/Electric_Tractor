// lib/gamepad_service.dart
import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:gamepads/gamepads.dart';

class GamepadService {
  GamepadService._();
  static final GamepadService instance = GamepadService._();

  // ===== UI-facing state =====
  final ValueNotifier<String?> lastPressed   = ValueNotifier<String?>(null);
  final ValueNotifier<String?> connectedName = ValueNotifier<String?>(null);
  final ValueNotifier<DateTime> lastEventAt  =
      ValueNotifier<DateTime>(DateTime.fromMillisecondsSinceEpoch(0));

  // Raw sticks ([-1..+1])
  final ValueNotifier<double> leftX  = ValueNotifier<double>(0.0);
  final ValueNotifier<double> leftY  = ValueNotifier<double>(0.0);
  final ValueNotifier<double> rightX = ValueNotifier<double>(0.0);
  final ValueNotifier<double> rightY = ValueNotifier<double>(0.0);

  // Processed controls for your app:
  // steer  = processed LEFT_X  ([-1..+1], left is negative)
  // throttle = processed LEFT_Y ([0..1], up/forward positive)
  final ValueNotifier<double> steer    = ValueNotifier<double>(0.0);
  final ValueNotifier<double> throttle = ValueNotifier<double>(0.0);

  // Optional trigger analogs [0..1]
  final ValueNotifier<double> l2Analog = ValueNotifier<double>(0.0);
  final ValueNotifier<double> r2Analog = ValueNotifier<double>(0.0);

  // ===== Canonical presses stream (buttons only) =====
  final _pressCtrl = StreamController<String>.broadcast();
  Stream<String> get canonicalPresses => _pressCtrl.stream;
  Stream<String?> get lastPressedStream => _pressCtrl.stream;

  // ===== Internals =====
  StreamSubscription<GamepadEvent>? _sub;
  Timer? _watchdog;

  bool _started = false;
  bool _starting = false;
  Duration _backoff = const Duration(milliseconds: 400);

  final Map<String, bool> _isDown = {};
  final Map<String, double> _lastVal = {};
  DateTime _lastUiEmit = DateTime.fromMillisecondsSinceEpoch(0);

  // Buttons/trigger edges
  static const double _pressThreshold   = 0.58;
  static const double _releaseThreshold = 0.40;
  static const Duration _minUiInterval  = Duration(milliseconds: 120);

  // Stick shaping
  double deadzone = 0.12;    // ignore tiny jitter
  double expo     = 0.35;    // 0 = linear, 0.3~0.5 = finer near center

  // Axis invert flags (tweak if your directions feel reversed)
  bool invertLeftY  = true;   // many drivers report up as negative
  bool invertRightY = true;
  bool invertLeftX  = false;
  bool invertRightX = false;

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

          // set name on first event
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

          // ---- HANDLE POV/HAT EVEN IF IT ARRIVES AS BUTTON/KEY ----
          final rawUpper = rawKey.toUpperCase().replaceAll(' ', '').replaceAll('-', '_');
          if (rawUpper == 'POV' || rawUpper.startsWith('POV_') || rawUpper == 'HAT_SWITCH') {
            _handlePov(vRaw is num ? vRaw.toDouble() : -1.0);
            return;
          }

          // ---------- AXIS / STICK / HAT / POV ----------
          final isAxisLike = typeStr.contains('axis') ||
                             typeStr.contains('stick') ||
                             typeStr.contains('pov')  ||
                             typeStr.contains('hat');
          if (isAxisLike) {
            final axisKey = _normalizeAxis(rawKey);
            final double vAxis = (vRaw is num ? vRaw.toDouble() : 0.0).clamp(-1.0, 1.0);

            switch (axisKey) {
              // LEFT stick (we’ll *display* as “L”)
              case 'LEFT_X': {
                double v = vAxis; if (invertLeftX) v = -v;
                leftX.value = v;
                _updateProcessed();            // refresh steer/throttle
                _maybeFlashStick('L');         // HUD label "L"
                break;
              }
              case 'LEFT_Y': {
                double v = vAxis; if (invertLeftY) v = -v;
                leftY.value = v;
                _updateProcessed();
                _maybeFlashStick('L');
                break;
              }

              // RIGHT stick (display as “R”)
              case 'RIGHT_X': {
                double v = vAxis; if (invertRightX) v = -v;
                rightX.value = v;
                _maybeFlashStick('R');
                break;
              }
              case 'RIGHT_Y': {
                double v = vAxis; if (invertRightY) v = -v;
                rightY.value = v;
                _maybeFlashStick('R');
                break;
              }

              // Separate L2/R2 axes -> [0..1] + hysteresis
              case 'L2': {
                final v01 = _toUnitInterval(vAxis);
                l2Analog.value = v01;
                _handleTriggerEdge('L2', v01);
                break;
              }
              case 'R2': {
                final v01 = _toUnitInterval(vAxis);
                r2Analog.value = v01;
                _handleTriggerEdge('R2', v01);
                break;
              }

              // Merged trigger axis (Z): negative -> L2, positive -> R2
              case 'TRIGGER_Z': {
                final dead = 0.15;
                if (vAxis <= -dead) {
                  final amt = (-vAxis).clamp(0.0, 1.0);
                  l2Analog.value = amt;
                  r2Analog.value = 0.0;
                  _handleTriggerEdge('L2', amt);
                  _isDown['R2'] = false;
                } else if (vAxis >= dead) {
                  final amt = (vAxis).clamp(0.0, 1.0);
                  r2Analog.value = amt;
                  l2Analog.value = 0.0;
                  _handleTriggerEdge('R2', amt);
                  _isDown['L2'] = false;
                } else {
                  l2Analog.value = 0.0;
                  r2Analog.value = 0.0;
                  _isDown['L2'] = false;
                  _isDown['R2'] = false;
                }
                break;
              }

              // D-Pad via HAT axes
              case 'HAT_X': _handleHatXY(dx: vAxis, dy: null); break;
              case 'HAT_Y': _handleHatXY(dx: null, dy: vAxis); break;

              // D-Pad via POV (angle/fraction/hundredths/index 0..3)
              case 'POV': _handlePov(vRaw is num ? vRaw.toDouble() : -1.0); break;
            }
            return;
          }

          // ---------- BUTTON / KEY ----------
          final key = _normalizeKey(rawKey);
          final isButtonLike  = typeStr.contains('button') || typeStr.contains('key');
          final isTriggerLike = _looksLikeTrigger(key);

          if (!isButtonLike && !isTriggerLike) return;

          final v = (vRaw is num ? vRaw.toDouble() : 0.0).clamp(0.0, 1.0);

          final wasDown = _isDown[key] ?? false;
          bool nowDown;
          if (isTriggerLike) {
            nowDown = !wasDown ? (v >= _pressThreshold) : (v >= _releaseThreshold);
          } else {
            nowDown = v > 0.5;
          }

          _lastVal[key] = v;
          _isDown[key]  = nowDown;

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
            if (connectedName.value != name) connectedName.value = name;
          } else if (connectedName.value == null || connectedName.value!.isEmpty) {
            connectedName.value = 'Controller ${pads.first.id}';
          }
        } else {
          if (connectedName.value != null) connectedName.value = null;
        }
      } catch (_) {}
    });
  }

  void _emitPress(String canonicalKey) {
    _pressCtrl.add(canonicalKey);
    final label = _mapToPs5(canonicalKey);
    lastPressed.value = label;
    Future.delayed(const Duration(milliseconds: 300), () {
      if (lastPressed.value == label) lastPressed.value = null;
    });
  }

  // Show “L” / “R” briefly when you move a stick past deadzone
  void _maybeFlashStick(String which) {
    final now = DateTime.now();
    if (now.difference(_lastUiEmit) < _minUiInterval) return;

    // Check movement magnitude vs deadzone
    double magL = (leftX.value * leftX.value + leftY.value * leftY.value).sqrt();
    double magR = (rightX.value * rightX.value + rightY.value * rightY.value).sqrt();
    final dz = deadzone + 0.02;

    bool shouldFlash =
        (which == 'L' && magL > dz) ||
        (which == 'R' && magR > dz);

    if (!shouldFlash) return;

    _lastUiEmit = now;
    lastPressed.value = which; // literally "L" or "R"
    Future.delayed(const Duration(milliseconds: 200), () {
      if (lastPressed.value == which) lastPressed.value = null;
    });
  }

  void _emitEdge(String key, bool down) {
    final was = _isDown[key] ?? false;
    if (down == was) return;
    _isDown[key] = down;
    if (down) {
      final now = DateTime.now();
      if (now.difference(_lastUiEmit) >= _minUiInterval) {
        _lastUiEmit = now;
        _emitPress(key);
      }
    }
  }

  // ------------------ NORMALIZATION ------------------

  String _normalizeKey(String raw) {
    var s = raw.toUpperCase().replaceAll(' ', '').replaceAll('-', '_');

    // Face aliases
    if (s == 'BUTTONSOUTH' || s == 'BUTTON_SOUTH') s = 'X';
    if (s == 'BUTTONEAST'  || s == 'BUTTON_EAST')  s = 'CIRCLE';
    if (s == 'BUTTONWEST'  || s == 'BUTTON_WEST')  s = 'SQUARE';
    if (s == 'BUTTONNORTH' || s == 'BUTTON_NORTH') s = 'TRIANGLE';

    // Xbox -> PS
    if (s == 'A') s = 'X';
    if (s == 'B') s = 'CIRCLE';
    if (s == 'X') s = 'SQUARE';
    if (s == 'Y') s = 'TRIANGLE';

    // Numbered buttons 0..15
    if (s.startsWith('BUTTON')) {
      final digits = RegExp(r'(\d+)').allMatches(s).map((m) => m.group(1)).toList();
      if (digits.isNotEmpty) {
        switch (digits.first) {
          case '0':  return 'SQUARE';
          case '1':  return 'X';
          case '2':  return 'CIRCLE';
          case '3':  return 'TRIANGLE';
          case '4':  return 'L1';
          case '5':  return 'R1';
          case '6':  return 'L2';
          case '7':  return 'R2';
          case '8':  return 'SHARE';
          case '9':  return 'OPTIONS';
          case '10': return 'L3';
          case '11': return 'R3';
          case '12': return 'DPAD_UP';
          case '13': return 'DPAD_DOWN';
          case '14': return 'DPAD_LEFT';
          case '15': return 'DPAD_RIGHT';
        }
      }
    }

    // Shoulders / triggers / sticks (aliases)
    if (s == 'LEFT_BUMPER'  || s == 'LB' || s == 'LEFTSHOULDER'  || s == 'LEFT_SHOULDER')  return 'L1';
    if (s == 'RIGHT_BUMPER' || s == 'RB' || s == 'RIGHTSHOULDER' || s == 'RIGHT_SHOULDER') return 'R1';
    if (s == 'LEFT_TRIGGER'  || s == 'LT' || s == 'LEFTTRIGGER'  || s == 'L2') return 'L2';
    if (s == 'RIGHT_TRIGGER' || s == 'RT' || s == 'RIGHTTRIGGER' || s == 'R2') return 'R2';
    if (s == 'LEFT_THUMB'  || s == 'LEFTTHUMB'  || s == 'LS' || s == 'L3') return 'L3';
    if (s == 'RIGHT_THUMB' || s == 'RIGHTTHUMB' || s == 'RS' || s == 'R3') return 'R3';

    // Vendor-specific triggers
    if (s == 'DWUPOS' || s == 'DW_U_POS' || s == 'RT_POS') return 'R2';
    if (s == 'DWVPOS' || s == 'DW_V_POS' || s == 'LT_POS') return 'L2';

    // D-Pad named keys
    if (s == 'DPAD_UP'    || s == 'DPADUP'    || s == 'HAT_UP'   || s == 'POV_UP')    return 'DPAD_UP';
    if (s == 'DPAD_DOWN'  || s == 'DPADDOWN'  || s == 'HAT_DOWN' || s == 'POV_DOWN')  return 'DPAD_DOWN';
    if (s == 'DPAD_LEFT'  || s == 'DPADLEFT'  || s == 'HAT_LEFT' || s == 'POV_LEFT')  return 'DPAD_LEFT';
    if (s == 'DPAD_RIGHT' || s == 'DPADRIGHT' || s == 'HAT_RIGHT'|| s == 'POV_RIGHT') return 'DPAD_RIGHT';

    // System / meta
    if (s == 'BACK' || s == 'SHARE' || s == 'SELECT') return 'SHARE';
    if (s == 'START' || s == 'OPTIONS') return 'OPTIONS';
    if (s == 'GUIDE' || s == 'PS' || s == 'HOME') return 'PS';

    const canonical = {
      'X','CIRCLE','SQUARE','TRIANGLE','L1','R1','L2','R2','L3','R3',
      'DPAD_UP','DPAD_DOWN','DPAD_LEFT','DPAD_RIGHT','SHARE','OPTIONS','PS'
    };
    if (canonical.contains(s)) return s;

    return s.isEmpty ? 'BUTTON' : s;
  }

  /// Normalize axes: sticks, triggers (separate or merged), D-Pad (HAT/POV),
  /// and vendor axes like DWXPOS/DWYPOS/DWZPOS.
  String _normalizeAxis(String raw) {
    var s = raw.toUpperCase().replaceAll(' ', '').replaceAll('-', '_');

    // --- Vendor-specific stick axes (your driver) ---
    // Map to LEFT/RIGHT stick channels (we label them “L” / “R” in HUD)
    if (s == 'DWXPOS' || s == 'DW_X_POS') return 'LEFT_X';
    if (s == 'DWYPOS' || s == 'DW_Y_POS') return 'LEFT_Y';
    if (s == 'DWZPOS' || s == 'DW_Z_POS') return 'RIGHT_X';   // your driver only showed Z; if you see DWWPOS use RIGHT_Y
    if (s == 'DWWPOS' || s == 'DW_W_POS') return 'RIGHT_Y';

    // Broad HAT/POV
    if (s.contains('HAT') && s.contains('X')) return 'HAT_X';
    if (s.contains('HAT') && s.contains('Y')) return 'HAT_Y';
    if (s == 'HATX' || s == 'HAT_X') return 'HAT_X';
    if (s == 'HATY' || s == 'HAT_Y') return 'HAT_Y';
    if (s.startsWith('POV') || s == 'POV' || s == 'POV_ANGLE' || s == 'HAT_SWITCH') return 'POV';
    if (s == 'DPAD_X' || s == 'ABS_DPAD_X') return 'HAT_X';
    if (s == 'DPAD_Y' || s == 'ABS_DPAD_Y') return 'HAT_Y';

    // Vendor triggers on axis streams
    if (s.contains('DWU')) return 'R2'; // Right trigger axis alias
    if (s.contains('DWV')) return 'L2'; // Left trigger axis alias

    // Generic sticks
    if (s == 'LX' || s == 'LEFTX'  || s == 'LEFT_X'  || s == 'AXIS_X')  return 'LEFT_X';
    if (s == 'LY' || s == 'LEFTY'  || s == 'LEFT_Y'  || s == 'AXIS_Y')  return 'LEFT_Y';
    if (s == 'RX' || s == 'RIGHTX' || s == 'RIGHT_X' || s == 'AXIS_RX') return 'RIGHT_X';
    if (s == 'RY' || s == 'RIGHTY' || s == 'RIGHT_Y' || s == 'AXIS_RY') return 'RIGHT_Y';

    // Triggers
    if (s == 'LTRIGGER' || s == 'LEFTTRIGGER'  || s == 'L2' || s == 'AXIS_LTRIGGER') return 'L2';
    if (s == 'RTRIGGER' || s == 'RIGHTTRIGGER' || s == 'R2' || s == 'AXIS_RTRIGGER') return 'R2';

    // Merged triggers axis
    if (s == 'Z' || s == 'AXIS_Z') return 'TRIGGER_Z';

    // Some stacks use RZ as separate R2
    if (s == 'RZ' || s == 'AXIS_RZ') return 'R2';

    // Default fallback
    return 'LEFT_X';
  }

  bool _looksLikeTrigger(String normKey) => normKey == 'L2' || normKey == 'R2';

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
      default:          return normKey;
    }
  }

  // ===== Processing helpers =====

  // Convert raw stick values into steer/throttle with deadzone + expo.
  void _updateProcessed() {
    // Steer from LEFT_X ([-1..+1])
    final sx = _shape(leftX.value, deadzone: deadzone, expo: expo);
    steer.value = sx;

    // Throttle from LEFT_Y ([0..1]) — forward only; negative becomes 0
    // If you want bidirectional speed, map like steer and keep sign.
    final ty = _shape(leftY.value, deadzone: deadzone, expo: expo);
    throttle.value = ty.clamp(0.0, 1.0);
  }

  // Deadzone + exponential curve.
  // Returns shaped value in [-1..+1].
  double _shape(double v, {required double deadzone, required double expo}) {
    double s = v;
    // apply deadzone
    if (s.abs() < deadzone) return 0.0;
    // rescale to full range after removing deadzone
    s = (s.abs() - deadzone) / (1.0 - deadzone) * s.sign;
    // exponential response (softer near center, stronger near edges)
    // expo in [0..1): 0=linear, 0.3..0.5 nice for driving
    final shaped = (1 - expo) * s + expo * s * s * s;
    return shaped.clamp(-1.0, 1.0);
  }

  void _handleTriggerEdge(String key, double v01) {
    final wasDown = _isDown[key] ?? false;
    final nowDown = !wasDown ? (v01 >= _pressThreshold) : (v01 >= _releaseThreshold);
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

  void _handleHatXY({double? dx, double? dy}) {
    if (dx != null) _lastVal['HAT_X'] = dx;
    if (dy != null) _lastVal['HAT_Y'] = dy;

    final x = _lastVal['HAT_X'] ?? 0.0;
    final y = _lastVal['HAT_Y'] ?? 0.0;

    const t = 0.5;
    final left  = x <= -t;
    final right = x >=  t;
    final up    = y <= -t; // many drivers: up = -1
    final down  = y >=  t;

    _emitEdge('DPAD_LEFT',  left);
    _emitEdge('DPAD_RIGHT', right);
    _emitEdge('DPAD_UP',    up);
    _emitEdge('DPAD_DOWN',  down);
  }

  void _handlePov(double raw) {
    if (raw < 0) {
      _emitEdge('DPAD_UP',    false);
      _emitEdge('DPAD_DOWN',  false);
      _emitEdge('DPAD_LEFT',  false);
      _emitEdge('DPAD_RIGHT', false);
      return;
    }

    bool up=false, right=false, down=false, left=false;

    if (raw >= 0 && raw <= 3) {
      final idx = raw.round();
      up    = idx == 0;
      right = idx == 1;
      down  = idx == 2;
      left  = idx == 3;
    } else {
      double angleDeg;
      if (raw <= 1.5) {
        angleDeg = raw * 360.0;           // fraction
      } else if (raw > 360.0) {
        angleDeg = (raw / 100.0);         // hundredths
      } else {
        angleDeg = raw;                   // degrees
      }

      double a = angleDeg % 360.0;
      if (a < 0) a += 360.0;
      bool within(double x, double lo, double hi) => (x >= lo && x <= hi);

      if (a >= 337.5 || a <= 22.5)  up = true;
      if (within(a, 67.5, 112.5))   right = true;
      if (within(a, 157.5, 202.5))  down = true;
      if (within(a, 247.5, 292.5))  left = true;
    }

    _emitEdge('DPAD_UP',    up);
    _emitEdge('DPAD_DOWN',  down);
    _emitEdge('DPAD_LEFT',  left);
    _emitEdge('DPAD_RIGHT', right);
  }

  double _toUnitInterval(double vAxis) {
    if (vAxis < 0) return ((vAxis + 1.0) / 2.0).clamp(0.0, 1.0);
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

// Simple extension for sqrt without importing dart:math outside this file
extension _Sqrt on double {
  double sqrt() => this < 0 ? 0 : MathLike.sqrt(this);
}

// Minimal sqrt helper (avoids extra import lines)
class MathLike {
  static double sqrt(double x) {
    // Newton's method (few iterations are enough for UI flash magnitude)
    if (x <= 0) return 0;
    double g = x;
    for (int i = 0; i < 6; i++) {
      g = 0.5 * (g + x / g);
    }
    return g;
  }
}
