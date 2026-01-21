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
import 'zigmo_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Hive.initFlutter();
  await ControllerStore.instance.init();

  ZigmoService.instance.start(
    preferredPortName: 'COM3',
    baud: 152000,
  );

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
          const ControllerOverlay(),
          const ZigmoOverlay(),
        ],
      ),
    );
  }
}

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  double speedMph = 0;
  int rpm = 0;
  double batteryPct = 0.76;
  double linkQuality = 0.82;
  bool eStop = false;
  String mode = 'Field';

  final List<double> presets = <double>[
    0.0, 0.5, 1.0, 1.5, 2.0, 2.5, 3.0, 4.0, 5.0, 6.0, 7.0, 8.0,
  ];
  int selectedPresetIdx = 2;

  double tempC = 24.3;
  bool frontCam = true;

  bool jsConnected = false;
  String lastButton = '—';
  double axisLX = 0, axisLY = 0, axisRX = 0, axisRY = 0;
  double deadzone = 0.08;
  bool invertY = true;

  int servoDeg = 0;

  Timer? _tick;
  final _rng = Random();

  late final VoidCallback _pressedListener;
  late final VoidCallback _connectedListener;
  late final VoidCallback _lxListener;
  late final VoidCallback _lyListener;
  StreamSubscription<AppAction>? _actionSub;

  StreamSubscription? _zigSub;
  late final VoidCallback _zigConnListener;

  final FocusNode _focusNode = FocusNode();

  @override
  void initState() {
    super.initState();

    invertY = ControllerStore.instance.invertY;
    deadzone = ControllerStore.instance.deadzone;

    final storedConnected = ControllerStore.instance.connected;
    final initialName = GamepadService.instance.connectedName.value;
    final hasPhysicalController = initialName != null && initialName.isNotEmpty;
    jsConnected = storedConnected && hasPhysicalController;

    _actionSub = InputRouter.instance.onAction.listen(_onAction);

    _pressedListener = () {
      final label = GamepadService.instance.lastPressed.value;
      if (label != null) setState(() => lastButton = label);
    };
    GamepadService.instance.lastPressed.addListener(_pressedListener);

    _connectedListener = () {
      final name = GamepadService.instance.connectedName.value;
      final connected = name != null && name.isNotEmpty;

      if (connected != jsConnected) {
        setState(() => jsConnected = connected);
        ControllerStore.instance.setConnected(jsConnected);
      }
    };
    GamepadService.instance.connectedName.addListener(_connectedListener);

    _lxListener = () {
      final v = GamepadService.instance.leftX.value;
      setState(() => axisLX = _applyDeadzone(v, deadzone));
    };
    _lyListener = () {
      final raw = GamepadService.instance.leftY.value;
      final y = invertY ? -raw : raw;
      setState(() => axisLY = _applyDeadzone(y, deadzone));
    };
    GamepadService.instance.leftX.addListener(_lxListener);
    GamepadService.instance.leftY.addListener(_lyListener);

    _zigConnListener = () {
      final connected = ZigmoService.instance.isConnected.value;
      final name = ZigmoService.instance.portName ?? 'serial';
      _showSnack(connected ? 'ZIGMO connected ($name)' : 'ZIGMO disconnected');
    };
    ZigmoService.instance.isConnected.addListener(_zigConnListener);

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

    _tick = Timer.periodic(const Duration(milliseconds: 300), (_) {
      if (!mounted) return;
      setState(() {
        final target = eStop ? 0.0 : presets[selectedPresetIdx];
        speedMph += (target - speedMph) * 0.25 + (_rng.nextDouble() - 0.5) * 0.2;
        speedMph = speedMph.clamp(0.0, 8.0).toDouble();

        rpm = (speedMph * 220 + _rng.nextInt(30)).round();
        batteryPct = max(0, batteryPct - 0.0008);

        linkQuality = (linkQuality + (_rng.nextDouble() - 0.5) * 0.02)
            .clamp(0.0, 1.0)
            .toDouble();

        tempC = (tempC + (_rng.nextDouble() - 0.5) * 0.2).clamp(-10.0, 60.0);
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

    _zigSub?.cancel();
    ZigmoService.instance.isConnected.removeListener(_zigConnListener);
    ZigmoService.instance.stop();

    _focusNode.dispose();
    super.dispose();
  }

  double _applyDeadzone(double v, double dz) {
    final a = v.abs();
    if (a <= dz) return 0.0;
    final scaled = (a - dz) / (1 - dz);
    return v.isNegative ? -scaled : scaled;
  }

  void _onAction(AppAction a) {
    switch (a) {
      case AppAction.estopToggle:
        setState(() => eStop = !eStop);
        break;

      case AppAction.modeToggle:
        _toggleMode();
        _showSnack('Mode: $mode');
        break;

      case AppAction.throttlePlus:
      case AppAction.presetPlus:
        nudgeSpeed(1);
        break;

      case AppAction.throttleMinus:
      case AppAction.presetMinus:
        nudgeSpeed(-1);
        break;

      case AppAction.boostLink:
        setState(() => linkQuality = (linkQuality + 0.1).clamp(0.0, 1.0));
        break;

      case AppAction.dropLink:
        setState(() => linkQuality = (linkQuality - 0.1).clamp(0.0, 1.0));
        break;

      case AppAction.flipCamera:
        setState(() => frontCam = !frontCam);
        _showSnack('Flip camera');
        break;

      case AppAction.cameraAnglePlus:
      case AppAction.cameraAngleMinus:
        break;

      case AppAction.servoUp:
        if (mode == 'Field') setState(() => servoDeg = 90);
        break;
      case AppAction.servoDown:
        if (mode == 'Field') setState(() => servoDeg = 0);
        break;
      case AppAction.servoLeft:
        if (mode == 'Field') setState(() => servoDeg = -90);
        break;
      case AppAction.servoRight:
        if (mode == 'Field') setState(() => servoDeg = 90);
        break;
    }
  }

  void _toggleMode() => setState(() => mode = (mode == 'Field') ? 'Road' : 'Field');

  void nudgeSpeed(double delta) {
    final current = presets[selectedPresetIdx];
    final step = (current < 3.0) ? 0.5 : 1.0;
    final dir = delta >= 0 ? 1.0 : -1.0;

    final t = (current + dir * step).clamp(0.0, 8.0);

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

  void setJsConnected(bool v) {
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

  void _toggleControllerConnection() {
    final name = GamepadService.instance.connectedName.value;
    final hasPhysicalController = name != null && name.isNotEmpty;

    if (!hasPhysicalController) {
      _showSnack('No controller detected. Plug in your joystick first.');
      return;
    }

    setState(() => jsConnected = !jsConnected);
    ControllerStore.instance.setConnected(jsConnected);
    _showSnack(jsConnected ? 'Controller connected' : 'Controller disconnected');
  }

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
    if (ok == true) setState(() => eStop = false);
  }

  KeyEventResult _onRawKey(FocusNode node, RawKeyEvent evt) {
    if (eStop && evt is RawKeyDownEvent) {
      if (evt.logicalKey == LogicalKeyboardKey.keyR) {
        _confirmResetEstop();
        return KeyEventResult.handled;
      }
    }
    return KeyEventResult.ignored;
  }

  void _openControllerConfig() {
    showModalBottomSheet(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (ctx) {
        return Padding(
          padding: EdgeInsets.only(
            left: 16,
            right: 16,
            top: 12,
            bottom: 16 + MediaQuery.of(ctx).viewInsets.bottom,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                height: 4,
                width: 44,
                margin: const EdgeInsets.only(bottom: 12),
                decoration: BoxDecoration(
                  color: Theme.of(ctx).dividerColor,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Row(
                children: [
                  const Icon(Icons.videogame_asset),
                  const SizedBox(width: 8),
                  const Text(
                    'Controller Settings',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                  ),
                  const Spacer(),
                  FilledButton.tonalIcon(
                    onPressed: () {
                      Navigator.pop(ctx);
                      _toggleControllerConnection();
                    },
                    icon: Icon(jsConnected ? Icons.link_off : Icons.link),
                    label: Text(jsConnected ? 'Disconnect' : 'Connect'),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  const Text('Invert Y'),
                  const Spacer(),
                  Switch(
                    value: invertY,
                    onChanged: (v) async {
                      setState(() => invertY = v);
                      await ControllerStore.instance.setInvertY(v);
                    },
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
                        setState(() => deadzone = v);
                        await ControllerStore.instance.setDeadzone(v);
                      },
                    ),
                  ),
                  Text(deadzone.toStringAsFixed(2)),
                ],
              ),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton.icon(
                  onPressed: () => Navigator.pop(ctx),
                  icon: const Icon(Icons.check),
                  label: const Text('Done'),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final steerRange = (mode == 'Road') ? 45.0 : 90.0;
    final frontSteerDeg = axisLY * steerRange;
    final rearSteerDeg = (mode == 'Field') ? -(axisLY * 90.0) : null;

    final left = LeftBody(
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
      frontLeftSteerDeg: frontSteerDeg,
      frontRightSteerDeg: frontSteerDeg,
      rearLeftSteerDeg: rearSteerDeg ?? frontSteerDeg,
      rearRightSteerDeg: rearSteerDeg ?? frontSteerDeg,
    );

    final right = RightBody(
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
      onFlipCamera: () => setState(() => frontCam = !frontCam),
      onToggleEstop: () => setState(() => eStop = !eStop),
      onNudgeSpeed: nudgeSpeed,
      onNextPreset: () => setState(() => selectedPresetIdx = (selectedPresetIdx + 1) % presets.length),
      onBoost: () => setState(() => linkQuality = (linkQuality + 0.1).clamp(0.0, 1.0)),
      onDrop: () => setState(() => linkQuality = (linkQuality - 0.1).clamp(0.0, 1.0)),
      onSetControllerConnected: setJsConnected,
    );

    return Focus(
      focusNode: _focusNode,
      autofocus: true,
      onKey: _onRawKey,
      child: Scaffold(
        // ✅ THIS IS THE MISSING PIECE
        appBar: PreferredSize(
          preferredSize: const Size.fromHeight(56),
          child: NavigationBarApp(
            linkPct: (linkQuality * 100).round(),
            batteryPct: (batteryPct * 100).round(),
            mode: mode,
            onToggleMode: _toggleMode,
            jsConnected: jsConnected,
            onOpenController: _openControllerConfig,
            onToggleControllerConnection: _toggleControllerConnection,
            onSetControllerConnected: setJsConnected,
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
                        _card(left),
                        const SizedBox(height: 16),
                        _card(right),
                      ],
                    );
                  }

                  return Padding(
                    padding: const EdgeInsets.all(16),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(flex: 1, child: _card(left)),
                        const SizedBox(width: 16),
                        Expanded(flex: 3, child: _card(right)),
                      ],
                    ),
                  );
                },
              ),
            ),
            if (eStop) Positioned.fill(child: EstopOverlay(onReset: _confirmResetEstop)),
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
}

// =======================
// ✅ PUBLIC overlays
// =======================

class EstopOverlay extends StatelessWidget {
  final VoidCallback onReset;
  const EstopOverlay({super.key, required this.onReset});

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
              const Icon(Icons.warning_amber_rounded, size: 80, color: Colors.white),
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
                style: TextStyle(fontSize: 16, color: Colors.white70),
              ),
              const SizedBox(height: 28),
              OutlinedButton.icon(
                onPressed: onReset,
                style: OutlinedButton.styleFrom(
                  side: const BorderSide(color: Colors.white),
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                ),
                icon: const Icon(Icons.restart_alt, color: Colors.white),
                label: const Text(
                  'Reset E-STOP',
                  style: TextStyle(color: Colors.white, fontSize: 18),
                ),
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

class ControllerOverlay extends StatefulWidget {
  const ControllerOverlay({super.key});

  @override
  State<ControllerOverlay> createState() => _ControllerOverlayState();
}

class _ControllerOverlayState extends State<ControllerOverlay> {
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
                      if (name != null && name.isNotEmpty) _lastName = name;

                      return ValueListenableBuilder<String?>(
                        valueListenable: GamepadService.instance.lastPressed,
                        builder: (context, btn, __) {
                          if (btn != null) _lastActivity = DateTime.now();

                          final idle = DateTime.now().difference(_lastActivity) > _idleBeforeWaiting;
                          final showWaiting = (_lastName == null || _lastName!.isEmpty) && idle;

                          final display =
                              showWaiting ? 'Waiting for controller…' : (_lastName ?? 'Controller');

                          return Text(
                            display,
                            style: TextStyle(
                              color: showWaiting ? scheme.onSurfaceVariant : scheme.onSurface,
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
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: scheme.outline),
                          ),
                          child: Text(
                            showing ? btn : 'Press a button',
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

class ZigmoOverlay extends StatefulWidget {
  const ZigmoOverlay({super.key});

  @override
  State<ZigmoOverlay> createState() => _ZigmoOverlayState();
}

class _ZigmoOverlayState extends State<ZigmoOverlay> {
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
                    color: connected ? scheme.onSurface : scheme.onSurfaceVariant,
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
