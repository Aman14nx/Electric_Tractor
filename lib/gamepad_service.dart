// lib/gamepad_service.dart
import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:gamepads/gamepads.dart';

/// What style of controller we want to show in the UI.
/// - psLike       => PS icons (×, ○, □, △)
/// - xboxLike     => Xbox labels (A, B, X, Y)
/// - logitechLike => Logitech (same labels as Xbox for now)
/// - auto         => try to detect from controller name
enum ControllerFlavor {
  auto,
  psLike,
  xboxLike,
  logitechLike,
}

class GamepadService {
  GamepadService._() {
    // Keep effectiveFlavor in sync anytime user setting or detection changes
    controllerFlavor.addListener(_recomputeEffectiveFlavor);
    detectedFlavor.addListener(_recomputeEffectiveFlavor);
    _recomputeEffectiveFlavor();
  }
  static final GamepadService instance = GamepadService._();

  // ===== UI-facing state =====
  final ValueNotifier<String?> lastPressed = ValueNotifier<String?>(null);
  final ValueNotifier<String?> connectedName = ValueNotifier<String?>(null);
  final ValueNotifier<DateTime> lastEventAt =
      ValueNotifier<DateTime>(DateTime.fromMillisecondsSinceEpoch(0));

  /// ✅ User setting (what dropdown chooses).
  /// DEFAULT: xboxLike because your main joystick is Logitech F310 (Xbox-like labels).
  final ValueNotifier<ControllerFlavor> controllerFlavor =
      ValueNotifier<ControllerFlavor>(ControllerFlavor.xboxLike);

  /// ✅ Detected flavor (updates from device name).
  final ValueNotifier<ControllerFlavor> detectedFlavor =
      ValueNotifier<ControllerFlavor>(ControllerFlavor.xboxLike);

  /// ✅ Effective flavor used for labels/icons everywhere in UI.
  /// If user chooses Auto => this follows detectedFlavor.
  /// If user chooses PS/Xbox/Logitech => this follows controllerFlavor.
  final ValueNotifier<ControllerFlavor> effectiveFlavor =
      ValueNotifier<ControllerFlavor>(ControllerFlavor.xboxLike);

  void _recomputeEffectiveFlavor() {
    final setting = controllerFlavor.value;
    final effective = (setting == ControllerFlavor.auto)
        ? detectedFlavor.value
        : setting;

    if (effectiveFlavor.value != effective) {
      effectiveFlavor.value = effective;
      if (kDebugMode) {
        print('[GamepadService] effectiveFlavor -> $effective '
            '(setting=$setting, detected=${detectedFlavor.value})');
      }
    }
  }

  // Raw sticks ([-1..+1])
  final ValueNotifier<double> leftX = ValueNotifier<double>(0.0);
  final ValueNotifier<double> leftY = ValueNotifier<double>(0.0);
  final ValueNotifier<double> rightX = ValueNotifier<double>(0.0);
  final ValueNotifier<double> rightY = ValueNotifier<double>(0.0);

  // Processed controls for your app
  final ValueNotifier<double> steer = ValueNotifier<double>(0.0);
  final ValueNotifier<double> throttle = ValueNotifier<double>(0.0);

  // Optional trigger analogs [0..1]
  final ValueNotifier<double> l2Analog = ValueNotifier<double>(0.0);
  final ValueNotifier<double> r2Analog = ValueNotifier<double>(0.0);

  // ===== Canonical presses stream (buttons only) =====
  final _pressCtrl = StreamController<String>.broadcast();
  Stream<String> get canonicalPresses => _pressCtrl.stream;
  Stream<String> get lastPressedStream => _pressCtrl.stream;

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
  static const double _pressThreshold = 0.58;
  static const double _releaseThreshold = 0.40;
  static const Duration _minUiInterval = Duration(milliseconds: 40);

  // Stick shaping
  double deadzone = 0.12; // ignore tiny jitter
  double expo = 0.35; // 0 = linear, 0.3~0.5 = finer near center

  // Axis invert flags (tweak if your directions feel reversed)
  bool invertLeftY = true; // many drivers report up as negative
  bool invertRightY = true;
  bool invertLeftX = false;
  bool invertRightX = false;

  Future<void> start() async {
    if (_started || _starting) return;
    _starting = true;
    if (kDebugMode) {
      print('[GamepadService] start() called');
    }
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

          if (kDebugMode) {
            print('[GamepadService] Event: '
                'id=${event.gamepadId}, key=${event.key}, '
                'type=${event.type}, value=${event.value}');
          }

          // set name on first event
          if (connectedName.value == null || connectedName.value!.isEmpty) {
            Gamepads.list().then((pads) {
              if (pads.isNotEmpty && pads.first.name.isNotEmpty) {
                connectedName.value = pads.first.name;
                _updateDetectedFromName(pads.first.name);
              } else {
                final fallback = 'Controller ${event.gamepadId}';
                connectedName.value = fallback;
                _updateDetectedFromName(fallback);
              }
            }).catchError((_) {
              final fallback = 'Controller ${event.gamepadId}';
              connectedName.value = fallback;
              _updateDetectedFromName(fallback);
            });
          }

          final rawKey = (event.key ?? '').trim();
          final rawUpper =
              rawKey.toUpperCase().replaceAll(' ', '').replaceAll('-', '_');
          final typeStr = event.type.toString().toLowerCase();
          final vRaw = (event.value ?? 0.0);

          // ---- HANDLE POV/HAT EVEN IF IT ARRIVES AS BUTTON/KEY ----
          if (rawUpper == 'POV' ||
              rawUpper.startsWith('POV_') ||
              rawUpper == 'HAT_SWITCH') {
            _handlePov(vRaw is num ? vRaw.toDouble() : -1.0);
            return;
          }

          // ---------- AXIS / STICK / HAT / POV ----------
          final isAxisLike = typeStr.contains('axis') ||
              typeStr.contains('stick') ||
              typeStr.contains('pov') ||
              typeStr.contains('hat');

          if (isAxisLike) {
            final axisKey = _normalizeAxis(rawUpper);
            final double vAxis = _normalizeAxisRange(vRaw); // [-1..+1]

            switch (axisKey) {
              // LEFT stick
              case 'LEFT_X':
                {
                  double v = vAxis;
                  if (invertLeftX) v = -v;
                  leftX.value = v;
                  _updateProcessed();
                  _maybeFlashStick('L');
                  break;
                }
              case 'LEFT_Y':
                {
                  double v = vAxis;
                  if (invertLeftY) v = -v;
                  leftY.value = v;
                  _updateProcessed();
                  _maybeFlashStick('L');
                  break;
                }

              // RIGHT stick
              case 'RIGHT_X':
                {
                  double v = vAxis;
                  if (invertRightX) v = -v;
                  rightX.value = v;
                  _maybeFlashStick('R');
                  break;
                }
              case 'RIGHT_Y':
                {
                  double v = vAxis;
                  if (invertRightY) v = -v;
                  rightY.value = v;
                  _maybeFlashStick('R');
                  break;
                }

              // Separate L2/R2 axes -> [0..1] + hysteresis
              case 'L2':
                {
                  final v01 = _toUnitInterval(vAxis);
                  l2Analog.value = v01;
                  _handleTriggerEdge('L2', v01);
                  break;
                }
              case 'R2':
                {
                  final v01 = _toUnitInterval(vAxis);
                  r2Analog.value = v01;
                  _handleTriggerEdge('R2', v01);
                  break;
                }

              // Merged trigger axis (Z): negative -> L2, positive -> R2
              case 'TRIGGER_Z':
                {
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
              case 'HAT_X':
                _handleHatXY(dx: vAxis, dy: null);
                break;
              case 'HAT_Y':
                _handleHatXY(dx: null, dy: vAxis);
                break;

              // D-Pad via POV
              case 'POV':
                _handlePov(vRaw is num ? vRaw.toDouble() : -1.0);
                break;
            }
            return;
          }

          // ---------- BUTTON / KEY ----------
          final key = _normalizeKey(rawUpper);
          final isButtonLike =
              typeStr.contains('button') || typeStr.contains('key');
          final isTriggerLike = _looksLikeTrigger(key);

          if (!isButtonLike && !isTriggerLike) return;

          final v = _toUnitIntervalRaw(vRaw); // robust 0..1 normalization

          final wasDown = _isDown[key] ?? false;
          bool nowDown;
          if (isTriggerLike) {
            nowDown =
                !wasDown ? (v >= _pressThreshold) : (v >= _releaseThreshold);
          } else {
            nowDown = v > 0.5;
          }

          _lastVal[key] = v;
          _isDown[key] = nowDown;

          if (!wasDown && nowDown) {
            final now = DateTime.now();
            if (now.difference(_lastUiEmit) >= _minUiInterval) {
              _lastUiEmit = now;
              _emitPress(key);
            }
          }
        },
        onError: (err, st) async {
          if (kDebugMode) {
            print('[GamepadService] ERROR: $err');
          }
          await _sub?.cancel();
          _sub = null;
          _backoff *= 2;
          if (_backoff > const Duration(seconds: 3)) {
            _backoff = const Duration(seconds: 3);
          }
          Future.delayed(_backoff, _listenSafely);
        },
        cancelOnError: false,
      );
      _backoff = const Duration(milliseconds: 400);
    } catch (e) {
      if (kDebugMode) {
        print('[GamepadService] listen failed: $e');
      }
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
              connectedName.value = name;
              _updateDetectedFromName(name);
            }
          } else if (connectedName.value == null ||
              connectedName.value!.isEmpty) {
            final fallback = 'Controller ${pads.first.id}';
            connectedName.value = fallback;
            _updateDetectedFromName(fallback);
          }
        } else {
          if (connectedName.value != null) connectedName.value = null;
        }
      } catch (_) {}
    });
  }

  /// ✅ Detect controller type from name (does NOT override user's dropdown choice).
  void _updateDetectedFromName(String name) {
    final lower = name.toLowerCase();

    ControllerFlavor detected;
    if (lower.contains('dualshock') ||
        lower.contains('dual sense') ||
        lower.contains('dualsense') ||
        lower.contains('ps4') ||
        lower.contains('ps5') ||
        lower.contains('playstation')) {
      detected = ControllerFlavor.psLike;
    } else if (lower.contains('logitech') ||
        lower.contains('f310') ||
        lower.contains('extreme 3d') ||
        lower.contains('3d pro')) {
      detected = ControllerFlavor.logitechLike;
    } else if (lower.contains('xbox')) {
      detected = ControllerFlavor.xboxLike;
    } else {
      detected = ControllerFlavor.xboxLike; // fallback
    }

    if (detectedFlavor.value != detected) {
      detectedFlavor.value = detected;
      if (kDebugMode) {
        print('[GamepadService] detectedFlavor -> $detected for name="$name"');
      }
    }
  }

  /// UI can manually force setting (Auto / PS / Xbox / Logitech)
  void setControllerFlavor(ControllerFlavor flavor) {
    controllerFlavor.value = flavor;
    if (kDebugMode) {
      print('[GamepadService] flavor manually set to $flavor');
    }
    // effective flavor recomputed by listener
  }

  void _emitPress(String canonicalKey) {
    _pressCtrl.add(canonicalKey);
    final label = _mapToLabel(canonicalKey);
    lastPressed.value = label;
    Future.delayed(const Duration(milliseconds: 200), () {
      if (lastPressed.value == label) lastPressed.value = null;
    });
  }

  // Show “L” / “R” briefly when you move a stick past deadzone
  void _maybeFlashStick(String which) {
    final now = DateTime.now();
    if (now.difference(_lastUiEmit) < _minUiInterval) return;

    final magL = (leftX.value * leftX.value + leftY.value * leftY.value).sqrt();
    final magR =
        (rightX.value * rightX.value + rightY.value * rightY.value).sqrt();
    final dz = deadzone + 0.02;

    final shouldFlash =
        (which == 'L' && magL > dz) || (which == 'R' && magR > dz);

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

  String _normalizeKey(String up) {
    var s = up;

    // Face aliases
    if (s == 'BUTTONSOUTH' || s == 'BUTTON_SOUTH') s = 'X';
    if (s == 'BUTTONEAST' || s == 'BUTTON_EAST') s = 'CIRCLE';
    if (s == 'BUTTONWEST' || s == 'BUTTON_WEST') s = 'SQUARE';
    if (s == 'BUTTONNORTH' || s == 'BUTTON_NORTH') s = 'TRIANGLE';

    // Xbox / Logitech -> PS-style canonical
    if (s == 'A') s = 'X';
    if (s == 'B') s = 'CIRCLE';
    if (s == 'X') s = 'SQUARE';
    if (s == 'Y') s = 'TRIANGLE';

    // Numbered buttons 0..15 (DirectInput)
    if (s.startsWith('BUTTON')) {
      final digits =
          RegExp(r'(\d+)').allMatches(s).map((m) => m.group(1)).toList();
      if (digits.isNotEmpty) {
        switch (digits.first) {
          case '0':
            return 'SQUARE';
          case '1':
            return 'X';
          case '2':
            return 'CIRCLE';
          case '3':
            return 'TRIANGLE';
          case '4':
            return 'L1';
          case '5':
            return 'R1';
          case '6':
            return 'L2';
          case '7':
            return 'R2';
          case '8':
            return 'SHARE';
          case '9':
            return 'OPTIONS';
          case '10':
            return 'L3';
          case '11':
            return 'R3';
          case '12':
            return 'DPAD_UP';
          case '13':
            return 'DPAD_DOWN';
          case '14':
            return 'DPAD_LEFT';
          case '15':
            return 'DPAD_RIGHT';
        }
      }
    }

    // Shoulders / triggers / sticks (aliases)
    if (s == 'LEFT_BUMPER' ||
        s == 'LB' ||
        s == 'LEFTSHOULDER' ||
        s == 'LEFT_SHOULDER') {
      return 'L1';
    }
    if (s == 'RIGHT_BUMPER' ||
        s == 'RB' ||
        s == 'RIGHTSHOULDER' ||
        s == 'RIGHT_SHOULDER') {
      return 'R1';
    }
    if (s == 'LEFT_TRIGGER' ||
        s == 'LT' ||
        s == 'LEFTTRIGGER' ||
        s == 'L2') {
      return 'L2';
    }
    if (s == 'RIGHT_TRIGGER' ||
        s == 'RT' ||
        s == 'RIGHTTRIGGER' ||
        s == 'R2') {
      return 'R2';
    }
    if (s == 'LEFT_THUMB' ||
        s == 'LEFTTHUMB' ||
        s == 'LS' ||
        s == 'L3') {
      return 'L3';
    }
    if (s == 'RIGHT_THUMB' ||
        s == 'RIGHTTHUMB' ||
        s == 'RS' ||
        s == 'R3') {
      return 'R3';
    }

    // Vendor-specific triggers
    if (s == 'DWUPOS' || s == 'DW_U_POS' || s == 'RT_POS') return 'R2';
    if (s == 'DWVPOS' || s == 'DW_V_POS' || s == 'LT_POS') return 'L2';

    // D-Pad named keys
    if (s == 'DPAD_UP' || s == 'DPADUP' || s == 'HAT_UP' || s == 'POV_UP') {
      return 'DPAD_UP';
    }
    if (s == 'DPAD_DOWN' ||
        s == 'DPADDOWN' ||
        s == 'HAT_DOWN' ||
        s == 'POV_DOWN') {
      return 'DPAD_DOWN';
    }
    if (s == 'DPAD_LEFT' ||
        s == 'DPADLEFT' ||
        s == 'HAT_LEFT' ||
        s == 'POV_LEFT') {
      return 'DPAD_LEFT';
    }
    if (s == 'DPAD_RIGHT' ||
        s == 'DPADRIGHT' ||
        s == 'HAT_RIGHT' ||
        s == 'POV_RIGHT') {
      return 'DPAD_RIGHT';
    }

    // System / meta
    if (s == 'BACK' || s == 'SHARE' || s == 'SELECT') return 'SHARE';
    if (s == 'START' || s == 'OPTIONS') return 'OPTIONS';
    if (s == 'GUIDE' || s == 'PS' || s == 'HOME') return 'PS';

    const canonical = {
      'X',
      'CIRCLE',
      'SQUARE',
      'TRIANGLE',
      'L1',
      'R1',
      'L2',
      'R2',
      'L3',
      'R3',
      'DPAD_UP',
      'DPAD_DOWN',
      'DPAD_LEFT',
      'DPAD_RIGHT',
      'SHARE',
      'OPTIONS',
      'PS'
    };
    if (canonical.contains(s)) return s;

    return s.isEmpty ? 'BUTTON' : s;
  }

  String _normalizeAxis(String up) {
    var s = up;

    if (s == 'DWXPOS' || s == 'DW_X_POS') return 'LEFT_X';
    if (s == 'DWYPOS' || s == 'DW_Y_POS') return 'LEFT_Y';
    if (s == 'DWZPOS' || s == 'DW_Z_POS') return 'RIGHT_X';
    if (s == 'DWWPOS' || s == 'DW_W_POS') return 'RIGHT_Y';

    if (s.contains('HAT') && s.contains('X')) return 'HAT_X';
    if (s.contains('HAT') && s.contains('Y')) return 'HAT_Y';
    if (s == 'HATX' || s == 'HAT_X') return 'HAT_X';
    if (s == 'HATY' || s == 'HAT_Y') return 'HAT_Y';
    if (s.startsWith('POV') ||
        s == 'POV' ||
        s == 'POV_ANGLE' ||
        s == 'HAT_SWITCH') {
      return 'POV';
    }
    if (s == 'DPAD_X' || s == 'ABS_DPAD_X') return 'HAT_X';
    if (s == 'DPAD_Y' || s == 'ABS_DPAD_Y') return 'HAT_Y';

    if (s.contains('DWU')) return 'R2';
    if (s.contains('DWV')) return 'L2';

    if (s == 'LX' || s == 'LEFTX' || s == 'LEFT_X' || s == 'AXIS_X') {
      return 'LEFT_X';
    }
    if (s == 'LY' || s == 'LEFTY' || s == 'LEFT_Y' || s == 'AXIS_Y') {
      return 'LEFT_Y';
    }
    if (s == 'RX' || s == 'RIGHTX' || s == 'RIGHT_X' || s == 'AXIS_RX') {
      return 'RIGHT_X';
    }
    if (s == 'RY' || s == 'RIGHTY' || s == 'RIGHT_Y' || s == 'AXIS_RY') {
      return 'RIGHT_Y';
    }

    if (s == 'LTRIGGER' ||
        s == 'LEFTTRIGGER' ||
        s == 'L2' ||
        s == 'AXIS_LTRIGGER') {
      return 'L2';
    }
    if (s == 'RTRIGGER' ||
        s == 'RIGHTTRIGGER' ||
        s == 'R2' ||
        s == 'AXIS_RTRIGGER') {
      return 'R2';
    }

    if (s == 'Z' || s == 'AXIS_Z') return 'TRIGGER_Z';
    if (s == 'RZ' || s == 'AXIS_RZ') return 'R2';

    return 'LEFT_X';
  }

  double _normalizeAxisRange(Object? raw) {
    if (raw is num) {
      final v = raw.toDouble();
      if (v >= -1.0 && v <= 1.0) return v;
      if (v >= 0.0 && v <= 65535.0) return (v / 32767.5) - 1.0;
      if (v >= 0.0 && v <= 255.0) return (v / 127.5) - 1.0;
      if (v >= -32768.0 && v <= 32767.0) return v / 32767.0;
      return v.clamp(-1.0, 1.0);
    }
    return 0.0;
  }

  double _toUnitInterval(double vAxis) {
    if (vAxis >= 0.0 && vAxis <= 1.0) return vAxis;
    if (vAxis < 0) return ((vAxis + 1.0) / 2.0).clamp(0.0, 1.0);
    return vAxis.clamp(0.0, 1.0);
  }

  double _toUnitIntervalRaw(Object? raw) {
    if (raw is num) {
      final v = raw.toDouble();
      if (v >= 0.0 && v <= 1.0) return v;
      if (v >= 0.0 && v <= 65535.0) return (v / 65535.0).clamp(0.0, 1.0);
      if (v >= 0.0 && v <= 255.0) return (v / 255.0).clamp(0.0, 1.0);
      if (v >= -32768.0 && v <= 32767.0) {
        return ((v + 32768.0) / 65535.0).clamp(0.0, 1.0);
      }
      return v.clamp(0.0, 1.0);
    }
    return 0.0;
  }

  bool _looksLikeTrigger(String normKey) => normKey == 'L2' || normKey == 'R2';

  /// Map canonical key to a nice label based on *effectiveFlavor*.
  String _mapToLabel(String normKey) {
    final flavor = effectiveFlavor.value;

    if (flavor == ControllerFlavor.xboxLike ||
        flavor == ControllerFlavor.logitechLike) {
      switch (normKey) {
        case 'X':
          return 'A';
        case 'CIRCLE':
          return 'B';
        case 'SQUARE':
          return 'X';
        case 'TRIANGLE':
          return 'Y';
        case 'L1':
          return 'LB';
        case 'R1':
          return 'RB';
        case 'L2':
          return 'LT';
        case 'R2':
          return 'RT';
        case 'L3':
          return 'LS';
        case 'R3':
          return 'RS';
        case 'DPAD_UP':
          return 'D-Pad Up';
        case 'DPAD_DOWN':
          return 'D-Pad Down';
        case 'DPAD_LEFT':
          return 'D-Pad Left';
        case 'DPAD_RIGHT':
          return 'D-Pad Right';
        case 'SHARE':
          return 'Back';
        case 'OPTIONS':
          return 'Start';
        case 'PS':
          return 'Guide';
        default:
          return normKey;
      }
    }

    // PS-style
    switch (normKey) {
      case 'X':
        return '× (Cross)';
      case 'CIRCLE':
        return '○ (Circle)';
      case 'SQUARE':
        return '□ (Square)';
      case 'TRIANGLE':
        return '△ (Triangle)';
      case 'L1':
        return 'L1';
      case 'R1':
        return 'R1';
      case 'L2':
        return 'L2';
      case 'R2':
        return 'R2';
      case 'L3':
        return 'L3';
      case 'R3':
        return 'R3';
      case 'DPAD_UP':
        return 'D-Pad Up';
      case 'DPAD_DOWN':
        return 'D-Pad Down';
      case 'DPAD_LEFT':
        return 'D-Pad Left';
      case 'DPAD_RIGHT':
        return 'D-Pad Right';
      case 'SHARE':
        return 'Share';
      case 'OPTIONS':
        return 'Options';
      case 'PS':
        return 'PS';
      default:
        return normKey;
    }
  }

  // ===== Processing helpers =====

  void _updateProcessed() {
    final sx = _shape(leftX.value, deadzone: deadzone, expo: expo);
    steer.value = sx;

    final ty = _shape(leftY.value, deadzone: deadzone, expo: expo);
    throttle.value = ty.clamp(0.0, 1.0);
  }

  double _shape(double v, {required double deadzone, required double expo}) {
    double s = v;
    if (s.abs() < deadzone) return 0.0;
    s = (s.abs() - deadzone) / (1.0 - deadzone) * s.sign;
    final shaped = (1 - expo) * s + expo * s * s * s;
    return shaped.clamp(-1.0, 1.0);
  }

  void _handleTriggerEdge(String key, double v01) {
    final wasDown = _isDown[key] ?? false;
    final nowDown =
        !wasDown ? (v01 >= _pressThreshold) : (v01 >= _releaseThreshold);
    _lastVal[key] = v01;
    _isDown[key] = nowDown;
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
    final left = x <= -t;
    final right = x >= t;
    final up = y <= -t;
    final down = y >= t;

    _emitEdge('DPAD_LEFT', left);
    _emitEdge('DPAD_RIGHT', right);
    _emitEdge('DPAD_UP', up);
    _emitEdge('DPAD_DOWN', down);
  }

  void _handlePov(double raw) {
    if (raw < 0) {
      _emitEdge('DPAD_UP', false);
      _emitEdge('DPAD_DOWN', false);
      _emitEdge('DPAD_LEFT', false);
      _emitEdge('DPAD_RIGHT', false);
      return;
    }

    bool up = false, right = false, down = false, left = false;

    if (raw >= 0 && raw <= 3) {
      final idx = raw.round();
      up = idx == 0;
      right = idx == 1;
      down = idx == 2;
      left = idx == 3;
    } else {
      double angleDeg;
      if (raw <= 1.5) {
        angleDeg = raw * 360.0;
      } else if (raw > 360.0) {
        angleDeg = (raw / 100.0);
      } else {
        angleDeg = raw;
      }

      double a = angleDeg % 360.0;
      if (a < 0) a += 360.0;
      bool within(double x, double lo, double hi) => (x >= lo && x <= hi);

      if (a >= 337.5 || a <= 22.5) up = true;
      if (within(a, 67.5, 112.5)) right = true;
      if (within(a, 157.5, 202.5)) down = true;
      if (within(a, 247.5, 292.5)) left = true;
    }

    _emitEdge('DPAD_UP', up);
    _emitEdge('DPAD_DOWN', down);
    _emitEdge('DPAD_LEFT', left);
    _emitEdge('DPAD_RIGHT', right);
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
    if (x <= 0) return 0;
    double g = x;
    for (int i = 0; i < 6; i++) {
      g = 0.5 * (g + x / g);
    }
    return g;
  }
}
