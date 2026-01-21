// lib/main.dart
import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'navigation.dart';
import 'left_body.dart';
import 'right_body.dart';
import 'controller_store.dart';

import 'actions.dart';
import 'input_router.dart';
import 'gamepad_service.dart';
import 'zigmo_service.dart'; // ZIGMO USB-serial listener

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Local storage (for controller settings)
  await Hive.initFlutter();
  await ControllerStore.instance.init(); // opens 'controller' box internally

  // Start ZIGMO (non-blocking; returns false if not found)
  ZigmoService.instance.start(
    preferredPortName: 'COM3', // <-- set your port here
    baud: 152000, // <-- your required baud
  );

  // Controller I/O + routing
  await GamepadService.instance.start();
  await InputRouter.instance.start();

  runApp(const TractorApp());
}

class TractorApp extends StatelessWidget {
  const TractorApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Electric Tractor UI',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.green),
        useMaterial3: true,
      ),
      home: const HomeShell(),
      builder: (context, child) => Stack(
        children: [
          if (child != null) child,
          const _ControllerOverlay(), // top-center, click-through, sticky name
          const _ZigmoOverlay(), // top-right ZIGMO status chip
        ],
      ),
    );
  }
}

/// Central state container for the demo.
/// Keeps telemetry + joystick and updates them on a timer.
/// Layout: left (25%) + right (75%).
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell>
    with SingleTickerProviderStateMixin {
  // ---- Telemetry / UI state ----
  double speedMph = 0;
  int rpm = 0;
  double batteryPct = 0.76; // 76%
  double linkQuality = 0.82; // 82%
  bool eStop = false;
  String mode = 'Field'; // Field | Road

  // Max 8 mph. 0.5 steps up to 3 mph, then 1 mph steps.
  final List<double> presets = <double>[
    0.0,
    0.5,
    1.0,
    1.5,
    2.0,
    2.5,
    3.0,
    4.0,
    5.0,
    6.0,
    7.0,
    8.0
  ];
  int selectedPresetIdx = 2; // start at 1.0 mph (index 2)

  // Temperature (°C) for left panel
  double tempC = 24.3;

  // Camera demo
  bool frontCam = true;

  // Joystick state
  bool jsConnected = false;
  String lastButton = '—';
  double axisLX = 0, axisLY = 0, axisRX = 0, axisRY = 0;
  double deadzone = 0.08;
  bool invertY = true;

  // Servo target (Field mode via D-Pad)
  int servoDeg = 0; // -90, 0, +90 (future: send to MCU)

  Timer? _tick;
  final _rng = Random();

  // Listeners/subscriptions
  late final VoidCallback _pressedListener; // for HUD label only
  late final VoidCallback _connectedListener;

  late final VoidCallback _lxListener;
  late final VoidCallback _lyListener;
  late final VoidCallback _rxListener;
  late final VoidCallback _ryListener;

  StreamSubscription<AppAction>? _actionSub;

  // subscription to ZIGMO events + connection listener
  StreamSubscription? _zigSub;
  late final VoidCallback _zigConnListener;

  // keyboard focus node to catch 'R' key while E-STOP active
  final FocusNode _focusNode = FocusNode();

  @override
  void initState() {
    super.initState();

    // ---- Load persisted controller settings (with defaults) ----
    invertY = ControllerStore.instance.invertY;
    deadzone = ControllerStore.instance.deadzone;

    // ✅ Apply to GamepadService too (so shaping/flash uses same tuning)
    GamepadService.instance.deadzone = deadzone;
    GamepadService.instance.invertLeftY = invertY;
    GamepadService.instance.invertRightY = invertY;

    // ✅ Restore saved UI/controller flavor (Auto/PS/Xbox/Logitech)
    final rawFlavor = ControllerStore.instance.flavorRaw;
    final restoredFlavor = _flavorFromRaw(rawFlavor);
    GamepadService.instance.setControllerFlavor(restoredFlavor);

    // ✅ Seed jsConnected from BOTH stored flag + real hardware presence
    final storedConnected = ControllerStore.instance.connected;
    final initialName = GamepadService.instance.connectedName.value;
    final hasPhysicalController =
        initialName != null && initialName.isNotEmpty;

    jsConnected = storedConnected && hasPhysicalController;

    // If box said "true" but there is no real controller, fix it
    if (storedConnected && !hasPhysicalController) {
      ControllerStore.instance.setConnected(false);
      jsConnected = false;
    }

    // ✅ ACTIONS — listen to high-level actions from InputRouter (AppAction)
    _actionSub = InputRouter.instance.onAction.listen(_onAction);

    // BUTTONS — listen only for a pretty label to show in HUD
    _pressedListener = () {
      final label = GamepadService.instance.lastPressed.value;
      if (label != null) setState(() => lastButton = label);
    };
    GamepadService.instance.lastPressed.addListener(_pressedListener);

    // CONNECTION name -> connected boolean (hardware truth source)
    _connectedListener = () {
      final name = GamepadService.instance.connectedName.value;
      final connected = name != null && name.isNotEmpty;

      // Hardware wins: if controller is unplugged, force jsConnected = false
      if (connected != jsConnected) {
        setState(() => jsConnected = connected);
        ControllerStore.instance.setConnected(jsConnected);
      }
    };
    GamepadService.instance.connectedName.addListener(_connectedListener);

    // ANALOG AXES from GamepadService
    _lxListener = () {
      final v = GamepadService.instance.leftX.value;
      setState(() => axisLX = _applyDeadzone(v, deadzone));
    };

    _lyListener = () {
      final raw = GamepadService.instance.leftY.value;
      final y = invertY ? -raw : raw;
      setState(() => axisLY = _applyDeadzone(y, deadzone));
    };

    _rxListener = () {
      final v = GamepadService.instance.rightX.value;
      setState(() => axisRX = _applyDeadzone(v, deadzone));
    };

    _ryListener = () {
      final raw = GamepadService.instance.rightY.value;
      final y = invertY ? -raw : raw;
      setState(() => axisRY = _applyDeadzone(y, deadzone));
    };

    GamepadService.instance.leftX.addListener(_lxListener);
    GamepadService.instance.leftY.addListener(_lyListener);
    GamepadService.instance.rightX.addListener(_rxListener);
    GamepadService.instance.rightY.addListener(_ryListener);

    // show toast when ZIGMO connects/disconnects
    _zigConnListener = () {
      final connected = ZigmoService.instance.isConnected.value;
      final name = ZigmoService.instance.portName ?? 'serial';
      _showSnack(
        connected ? 'ZIGMO connected ($name)' : 'ZIGMO disconnected',
      );
    };
    ZigmoService.instance.isConnected.addListener(_zigConnListener);

    // Listen for ZIGMO key-fob events (1..4)
    _zigSub = ZigmoService.instance.events.listen((ev) {
      switch (ev.button) {
        case ZigmoButton.one:
          if (!eStop) setState(() => eStop = true);
          setState(() => lastButton = 'FOB-1');
          break;
        case ZigmoButton.two:
          setState(() => lastButton = 'FOB-2');
          _confirmResetEstop();
          break;
        case ZigmoButton.three:
          setState(() => lastButton = 'FOB-3');
          break;
        case ZigmoButton.four:
          setState(() => lastButton = 'FOB-4');
          break;
        case ZigmoButton.unknown:
          break;
      }
    });

    // Telemetry tick (no random axis mock anymore)
    _tick = Timer.periodic(const Duration(milliseconds: 300), (_) {
      if (!mounted) return;
      setState(() {
        // speed follows selected preset unless E-STOP
        final target = eStop ? 0.0 : presets[selectedPresetIdx];
        speedMph += (target - speedMph) * 0.25 +
            (_rng.nextDouble() - 0.5) * 0.2;
        speedMph = speedMph.clamp(0.0, 8.0).toDouble();

        rpm = (speedMph * 220 + _rng.nextInt(30)).round();
        batteryPct = max(0, batteryPct - 0.0008);

        linkQuality = (linkQuality + (_rng.nextDouble() - 0.5) * 0.02)
            .clamp(0.0, 1.0)
            .toDouble();

        // light temperature drift (bounds ~ -10..60 °C)
        tempC =
            (tempC + (_rng.nextDouble() - 0.5) * 0.2).clamp(-10.0, 60.0);
      });
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    _actionSub?.cancel();

    GamepadService.instance.lastPressed.removeListener(_pressedListener);
    GamepadService.instance.connectedName.removeListener(_connectedListener);

    GamepadService.instance.leftX.removeListener(_lxListener);
    GamepadService.instance.leftY.removeListener(_lyListener);
    GamepadService.instance.rightX.removeListener(_rxListener);
    GamepadService.instance.rightY.removeListener(_ryListener);

    _zigSub?.cancel();
    ZigmoService.instance.isConnected.removeListener(_zigConnListener);

    // NOTE: if you don't want ZIGMO to stop when leaving HomeShell,
    // remove the next line and manage stop() at app shutdown instead.
    ZigmoService.instance.stop();

    _focusNode.dispose();
    super.dispose();
  }

  // ---- Helpers: deadzone ----
  double _applyDeadzone(double v, double dz) {
    final a = v.abs();
    if (a <= dz) return 0.0;
    final scaled = (a - dz) / (1 - dz);
    return v.isNegative ? -scaled : scaled;
  }

  // ---- High-level action handler (from InputRouter) ----
  void _onAction(AppAction a) {
    switch (a) {
      // Safety / global
      case AppAction.estopToggle:
        toggleEstop();
        break;

      case AppAction.modeToggle:
        toggleMode();
        _showSnack('Mode: $mode');
        break;

      // Throttle/speed nudges
      case AppAction.throttlePlus:
        nudgeSpeed(1);
        break;
      case AppAction.throttleMinus:
        nudgeSpeed(-1);
        break;

      // Preset selection
      case AppAction.presetPlus:
        nextPreset();
        break;
      case AppAction.presetMinus:
        prevPreset();
        break;

      // Link mock (silent)
      case AppAction.boostLink:
        boostLink();
        break;
      case AppAction.dropLink:
        dropLink();
        break;

      // Camera (only flip shows toast)
      case AppAction.cameraAnglePlus:
        break;
      case AppAction.cameraAngleMinus:
        break;
      case AppAction.flipCamera:
        flipCamera();
        _showSnack('Flip camera');
        break;

      // Servo (silent)
      case AppAction.servoUp:
        if (mode == 'Field') {
          setState(() => servoDeg = 90);
        }
        break;
      case AppAction.servoDown:
        if (mode == 'Field') {
          setState(() => servoDeg = 0);
        }
        break;
      case AppAction.servoLeft:
        if (mode == 'Field') {
          setState(() => servoDeg = -90);
        }
        break;
      case AppAction.servoRight:
        if (mode == 'Field') {
          setState(() => servoDeg = 90);
        }
        break;
    }
  }

  // ---- Actions (shared callbacks passed to children) ----
  void toggleMode() =>
      setState(() => mode = (mode == 'Field') ? 'Road' : 'Field');

  void toggleEstop() => setState(() => eStop = !eStop);

  void nudgeSpeed(double delta) {
    final double current = presets[selectedPresetIdx];
    final double step = (current < 3.0) ? 0.5 : 1.0;
    final double dir = delta >= 0 ? 1.0 : -1.0;

    final double t = (current + dir * step).clamp(0.0, 8.0);

    // snap to the closest preset entry
    int closestIdx = 0;
    double best = double.infinity;
    for (int i = 0; i < presets.length; i++) {
      final d = (presets[i] - t).abs();
      if (d < best) {
        best = d;
        closestIdx = i;
      }
    }
    setState(() => selectedPresetIdx = closestIdx);
  }

  void nextPreset() => setState(() =>
      selectedPresetIdx = (selectedPresetIdx + 1) % presets.length);

  void prevPreset() => setState(() =>
      selectedPresetIdx = (selectedPresetIdx - 1 + presets.length) % presets.length);

  void flipCamera() => setState(() => frontCam = !frontCam);

  void boostLink() => setState(() {
        linkQuality = (linkQuality + 0.1).clamp(0.0, 1.0).toDouble();
      });

  void dropLink() => setState(() {
        linkQuality = (linkQuality - 0.1).clamp(0.0, 1.0).toDouble();
      });

  // controller config (used by RightBody + other places)
  void setJsConnected(bool v) {
    // ✅ Central hardware gate: NO logical "connected" without a real joystick.
    final name = GamepadService.instance.connectedName.value;
    final hasPhysicalController = name != null && name.isNotEmpty;

    if (!hasPhysicalController && v) {
      _showSnack('No controller detected. Plug in your joystick first.');
      return;
    }

    final next = v && hasPhysicalController;
    setState(() => jsConnected = next);
    ControllerStore.instance.setConnected(next);
  }

  void setInvertY(bool v) {
    setState(() => invertY = v);
    ControllerStore.instance.setInvertY(v);

    // ✅ keep GamepadService consistent
    GamepadService.instance.invertLeftY = v;
    GamepadService.instance.invertRightY = v;
  }

  void setDeadzone(double v) {
    setState(() => deadzone = v);
    ControllerStore.instance.setDeadzone(v);

    // ✅ keep GamepadService consistent
    GamepadService.instance.deadzone = v;
  }

  // ---- Helpers ----
  void _showSnack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), duration: const Duration(seconds: 2)),
    );
  }

  Future<void> _confirmResetEstop() async {
    if (!eStop) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Reset E-STOP?'),
        content: const Text('Confirm the area is safe and the tractor is clear.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Reset'),
          ),
        ],
      ),
    );
    if (ok == true) {
      setState(() => eStop = false);
    }
  }

  // Raw keyboard so "R" works during E-STOP overlay
  void _onRawKey(RawKeyEvent evt) {
    if (eStop && evt is RawKeyDownEvent) {
      if (evt.logicalKey == LogicalKeyboardKey.keyR) {
        _confirmResetEstop();
      }
    }
  }

  // ✅ Flavor persistence helper
  ControllerFlavor _flavorFromRaw(String raw) {
    switch (raw.trim()) {
      case 'psLike':
        return ControllerFlavor.psLike;
      case 'xboxLike':
        return ControllerFlavor.xboxLike;
      case 'logitechLike':
        return ControllerFlavor.logitechLike;
      case 'auto':
      default:
        return ControllerFlavor.auto;
    }
  }

  String _rawFromFlavor(ControllerFlavor f) {
    switch (f) {
      case ControllerFlavor.psLike:
        return 'psLike';
      case ControllerFlavor.xboxLike:
        return 'xboxLike';
      case ControllerFlavor.logitechLike:
        return 'logitechLike';
      case ControllerFlavor.auto:
      default:
        return 'auto';
    }
  }

  @override
  Widget build(BuildContext context) {
    // ---- Steering calculations ----
    final double steerRange = (mode == 'Road') ? 45.0 : 90.0;
    final double frontSteerDeg = axisLY * steerRange;
    final double? rearSteerDeg = (mode == 'Field') ? -(axisLY * 90.0) : null;

    // Mirror joystick-based steering to all 4 wheels.
    final double frontLeftSteerDeg = frontSteerDeg;
    final double frontRightSteerDeg = frontSteerDeg;
    final double rearLeftSteerDeg = rearSteerDeg ?? frontSteerDeg;
    final double rearRightSteerDeg = rearSteerDeg ?? frontSteerDeg;

    return RawKeyboardListener(
      focusNode: _focusNode,
      autofocus: true,
      onKey: _onRawKey,
      child: Scaffold(
        appBar: PreferredSize(
          preferredSize: const Size.fromHeight(56),
          child: NavigationBarApp(
            linkPct: (linkQuality * 100).round(),
            batteryPct: (batteryPct * 100).round(),
            mode: mode,
            onToggleMode: toggleMode,
            jsConnected: jsConnected,
            onOpenController: _openControllerConfig,
            onToggleControllerConnection: () {
              final name = GamepadService.instance.connectedName.value;
              final hasPhysicalController = name != null && name.isNotEmpty;

              if (!hasPhysicalController) {
                _showSnack('No controller detected. Plug in your joystick first.');
                return;
              }

              setState(() => jsConnected = !jsConnected);
              ControllerStore.instance.setConnected(jsConnected);

              _showSnack(jsConnected
                  ? 'Controller connected'
                  : 'Controller disconnected');
            },
            onSetControllerConnected: (v) {
              setJsConnected(v);
            },
          ),
        ),
        body: Stack(
          children: [
            IgnorePointer(
              ignoring: eStop,
              child: LayoutBuilder(
                builder: (context, c) {
                  final isWide = c.maxWidth >= 900;

                  if (!isWide) {
                    return ListView(
                      padding: const EdgeInsets.all(16),
                      children: [
                        _card(
                          LeftBody(
                            speedMph: speedMph,
                            linkQuality: linkQuality,
                            selectedPreset: presets[selectedPresetIdx].round(),
                            tempC: tempC,
                            mode: mode,
                            frontSteerDeg: frontSteerDeg,
                            rearSteerDeg: rearSteerDeg,
                            isSteering: false,
                            teamImage: null,
                            imageCaption: 'Team — Field test day',
                            frontLeftSteerDeg: frontLeftSteerDeg,
                            frontRightSteerDeg: frontRightSteerDeg,
                            rearLeftSteerDeg: rearLeftSteerDeg,
                            rearRightSteerDeg: rearRightSteerDeg,
                          ),
                        ),
                        const SizedBox(height: 16),
                        _card(
                          RightBody(
                            speedMph: speedMph,
                            rpm: rpm,
                            linkQuality: linkQuality,
                            batteryPct: batteryPct,
                            eStop: eStop,
                            mode: mode,
                            presets: presets,
                            selectedPresetIdx: selectedPresetIdx,
                            frontCam: frontCam,
                            jsConnected: jsConnected,
                            lastButton: lastButton,
                            axisLX: axisLX,
                            axisLY: axisLY,
                            axisRX: axisRX,
                            axisRY: axisRY,
                            onFlipCamera: flipCamera,
                            onToggleEstop: toggleEstop,
                            onNudgeSpeed: nudgeSpeed,
                            onNextPreset: nextPreset,
                            onBoost: boostLink,
                            onDrop: dropLink,
                            onSetControllerConnected: setJsConnected,
                          ),
                        ),
                      ],
                    );
                  }

                  return Padding(
                    padding: const EdgeInsets.all(16),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          flex: 1,
                          child: _card(
                            LeftBody(
                              speedMph: speedMph,
                              linkQuality: linkQuality,
                              selectedPreset: presets[selectedPresetIdx].round(),
                              tempC: tempC,
                              mode: mode,
                              frontSteerDeg: frontSteerDeg,
                              rearSteerDeg: rearSteerDeg,
                              isSteering: false,
                              teamImage: null,
                              imageCaption: 'Team — Field test day',
                              frontLeftSteerDeg: frontLeftSteerDeg,
                              frontRightSteerDeg: frontRightSteerDeg,
                              rearLeftSteerDeg: rearLeftSteerDeg,
                              rearRightSteerDeg: rearRightSteerDeg,
                            ),
                          ),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          flex: 3,
                          child: _card(
                            RightBody(
                              speedMph: speedMph,
                              rpm: rpm,
                              linkQuality: linkQuality,
                              batteryPct: batteryPct,
                              eStop: eStop,
                              mode: mode,
                              presets: presets,
                              selectedPresetIdx: selectedPresetIdx,
                              frontCam: frontCam,
                              jsConnected: jsConnected,
                              lastButton: lastButton,
                              axisLX: axisLX,
                              axisLY: axisLY,
                              axisRX: axisRX,
                              axisRY: axisRY,
                              onFlipCamera: flipCamera,
                              onToggleEstop: toggleEstop,
                              onNudgeSpeed: nudgeSpeed,
                              onNextPreset: nextPreset,
                              onBoost: boostLink,
                              onDrop: dropLink,
                              onSetControllerConnected: setJsConnected,
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
            if (eStop)
              Positioned.fill(
                child: _EstopOverlay(onReset: _confirmResetEstop),
              ),
          ],
        ),
      ),
    );
  }

  Widget _card(Widget child) => Card(
        elevation: 2,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        child: Padding(padding: const EdgeInsets.all(16), child: child),
      );

  void _openControllerConfig() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (context) {
        return DraggableScrollableSheet(
          initialChildSize: 0.6,
          minChildSize: 0.3,
          maxChildSize: 0.95,
          expand: false,
          builder: (context, scrollController) {
            return SingleChildScrollView(
              controller: scrollController,
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
              child: StatefulBuilder(
                builder: (context, setModal) {
                  Future<void> toggleConnect() async {
                    final name = GamepadService.instance.connectedName.value;
                    final hasPhysicalController =
                        name != null && name.isNotEmpty;

                    if (!hasPhysicalController) {
                      _showSnack('No controller detected. Plug in your joystick first.');
                      return;
                    }

                    setModal(() => jsConnected = !jsConnected);
                    setState(() {});
                    await ControllerStore.instance.setConnected(jsConnected);

                    _showSnack(jsConnected
                        ? 'Controller connected'
                        : 'Controller disconnected');
                  }

                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Center(
                        child: Container(
                          height: 4,
                          width: 44,
                          margin: const EdgeInsets.only(bottom: 12),
                          decoration: BoxDecoration(
                            color: Theme.of(context).dividerColor,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                      Row(
                        children: [
                          const Icon(Icons.videogame_asset),
                          const SizedBox(width: 8),
                          const Text(
                            'Controller Settings',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const Spacer(),
                          FilledButton.tonalIcon(
                            onPressed: toggleConnect,
                            icon: Icon(jsConnected ? Icons.link_off : Icons.link),
                            label: Text(jsConnected ? 'Disconnect' : 'Connect'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),

                      Row(
                        children: [
                          const Text(
                            'Profile:',
                            style: TextStyle(fontWeight: FontWeight.w600),
                          ),
                          const SizedBox(width: 12),
                          ValueListenableBuilder<ControllerFlavor>(
                            valueListenable:
                                GamepadService.instance.controllerFlavor,
                            builder: (context, flavor, _) {
                              return DropdownButton<ControllerFlavor>(
                                value: flavor,
                                underline: const SizedBox.shrink(),
                                onChanged: (newFlavor) async {
                                  if (newFlavor == null) return;
                                  GamepadService.instance
                                      .setControllerFlavor(newFlavor);
                                  await ControllerStore.instance
                                      .setFlavorRaw(_rawFromFlavor(newFlavor));
                                },
                                items: const [
                                  DropdownMenuItem(
                                    value: ControllerFlavor.auto,
                                    child: Text('Auto (detect)'),
                                  ),
                                  DropdownMenuItem(
                                    value: ControllerFlavor.psLike,
                                    child: Text('PlayStation'),
                                  ),
                                  DropdownMenuItem(
                                    value: ControllerFlavor.xboxLike,
                                    child: Text('Xbox'),
                                  ),
                                  DropdownMenuItem(
                                    value: ControllerFlavor.logitechLike,
                                    child: Text('Logitech'),
                                  ),
                                ],
                              );
                            },
                          ),
                          const Spacer(),
                          Row(
                            children: [
                              const Text('Invert Y'),
                              Switch(
                                value: invertY,
                                onChanged: (v) async {
                                  setModal(() => invertY = v);
                                  setState(() {});
                                  await ControllerStore.instance.setInvertY(v);

                                  GamepadService.instance.invertLeftY = v;
                                  GamepadService.instance.invertRightY = v;
                                },
                              ),
                            ],
                          ),
                        ],
                      ),

                      Row(
                        children: [
                          const Text('Deadzone'),
                          Expanded(
                            child: Slider(
                              value: deadzone,
                              min: 0.0,
                              max: 0.3,
                              onChanged: (v) async {
                                setModal(() => deadzone = v);
                                setState(() {});
                                await ControllerStore.instance.setDeadzone(v);

                                GamepadService.instance.deadzone = v;
                              },
                            ),
                          ),
                          Text(deadzone.toStringAsFixed(2)),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: const [
                          Chip(label: Text('LX → Throttle (mph Δ)')),
                          Chip(label: Text('LY → Steering')),
                          Chip(label: Text('RX → Cam Pan')),
                          Chip(label: Text('RY → Cam Tilt')),
                          Chip(label: Text('X → E-STOP')),
                          Chip(label: Text('O → Mode Toggle')),
                          Chip(label: Text('R1 → Preset +')),
                          Chip(label: Text('L1 → Preset −')),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Align(
                        alignment: Alignment.centerRight,
                        child: FilledButton.icon(
                          onPressed: () => Navigator.pop(context),
                          icon: const Icon(Icons.check),
                          label: const Text('Done'),
                        ),
                      ),
                    ],
                  );
                },
              ),
            );
          },
        );
      },
    );
  }
}

class _EstopOverlay extends StatelessWidget {
  final VoidCallback onReset;
  const _EstopOverlay({required this.onReset});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.error.withOpacity(0.92),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.warning_amber_rounded,
                  size: 80, color: Colors.white),
              const SizedBox(height: 12),
              const Text(
                'E-STOP PRESSED',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 44,
                  fontWeight: FontWeight.w900,
                  color: Colors.white,
                  height: 1.0,
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'All motion halted. Verify safe conditions before resetting.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 16,
                  color: Colors.white70,
                ),
              ),
              const SizedBox(height: 28),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  OutlinedButton.icon(
                    onPressed: onReset,
                    style: OutlinedButton.styleFrom(
                      side: const BorderSide(color: Colors.white),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 20, vertical: 14),
                    ),
                    icon: const Icon(Icons.restart_alt, color: Colors.white),
                    label: const Text(
                      'Reset E-STOP',
                      style: TextStyle(color: Colors.white, fontSize: 18),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              const Text(
                'Tip: Press “R” or FOB Button 2 to reset.',
                style: TextStyle(color: Colors.white70),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ControllerOverlay extends StatefulWidget {
  const _ControllerOverlay();

  @override
  State<_ControllerOverlay> createState() => _ControllerOverlayState();
}

class _ControllerOverlayState extends State<_ControllerOverlay> {
  String? _lastName;
  DateTime _lastActivity = DateTime.fromMillisecondsSinceEpoch(0);

  static const Duration _idleBeforeWaiting = Duration(seconds: 5);

  @override
  void initState() {
    super.initState();
    _lastName = GamepadService.instance.connectedName.value;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return IgnorePointer(
      ignoring: true,
      child: Align(
        alignment: Alignment.topCenter,
        child: Padding(
          padding: const EdgeInsets.only(top: 8.0),
          child: Material(
            elevation: 6,
            borderRadius: BorderRadius.circular(12),
            color: scheme.surface.withOpacity(0.90),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.videogame_asset_outlined, size: 18),
                  const SizedBox(width: 8),
                  ValueListenableBuilder<String?>(
                    valueListenable: GamepadService.instance.connectedName,
                    builder: (context, name, _) {
                      if (name != null && name.isNotEmpty) {
                        _lastName = name;
                      }
                      return ValueListenableBuilder<String?>(
                        valueListenable: GamepadService.instance.lastPressed,
                        builder: (context, btn, __) {
                          if (btn != null) {
                            _lastActivity = DateTime.now();
                          }
                          final idle = DateTime.now().difference(_lastActivity) >
                              _idleBeforeWaiting;
                          final showWaiting =
                              (_lastName == null || _lastName!.isEmpty) && idle;
                          final display = showWaiting
                              ? 'Waiting for controller…'
                              : (_lastName ?? 'Controller');

                          return Text(
                            display,
                            style: TextStyle(
                              color: showWaiting
                                  ? scheme.onSurfaceVariant
                                  : scheme.onSurface,
                              fontWeight: FontWeight.w600,
                            ),
                          );
                        },
                      );
                    },
                  ),
                  const SizedBox(width: 12),
                  ValueListenableBuilder<String?>(
                    valueListenable: GamepadService.instance.lastPressed,
                    builder: (context, btn, _) {
                      final showing = btn != null;
                      return AnimatedOpacity(
                        duration: const Duration(milliseconds: 120),
                        opacity: showing ? 1 : 0.25,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: scheme.outline),
                          ),
                          child: Text(
                            showing ? btn! : 'Press a button',
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ZigmoOverlay extends StatefulWidget {
  const _ZigmoOverlay();

  @override
  State<_ZigmoOverlay> createState() => _ZigmoOverlayState();
}

class _ZigmoOverlayState extends State<_ZigmoOverlay> {
  @override
  void initState() {
    super.initState();
    ZigmoService.instance.isConnected.addListener(_onConn);
  }

  @override
  void dispose() {
    ZigmoService.instance.isConnected.removeListener(_onConn);
    super.dispose();
  }

  void _onConn() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final connected = ZigmoService.instance.isConnected.value;
    final port = ZigmoService.instance.portName ?? '—';
    final scheme = Theme.of(context).colorScheme;

    return IgnorePointer(
      ignoring: true,
      child: Align(
        alignment: const Alignment(0.55, -0.96),
        child: Material(
          elevation: 6,
          borderRadius: BorderRadius.circular(12),
          color: scheme.surface.withOpacity(0.92),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  connected ? Icons.usb_rounded : Icons.usb_off_rounded,
                  size: 18,
                  color: connected ? scheme.primary : scheme.onSurfaceVariant,
                ),
                const SizedBox(width: 6),
                Text(
                  connected ? 'ZIGMO: $port' : 'ZIGMO: offline',
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color:
                        connected ? scheme.onSurface : scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
