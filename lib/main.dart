// lib/main.dart
import 'dart:async';
import 'dart:math';
import 'package:demo/controller_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'navigation.dart';
import 'left_body.dart';
import 'right_body.dart';
import 'controller_store.dart';


import 'gamepad_indicator.dart'; // still imported if you use it elsewhere
import 'gamepad_service.dart';
import 'zigmo_service.dart'; // ZIGMO USB-serial listener

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Local storage (for controller settings)
  await Hive.initFlutter();
  await Hive.openBox('controller');
  await ControllerStore.instance.init();

  // Start ZIGMO (non-blocking; returns false if not found)
  ZigmoService.instance.start(
    preferredPortName: 'COM3', // <-- set your port here
    baud: 152000,              // <-- your required baud
  );

  // Start the controller listener once before building the app.
  await GamepadService.instance.start();

  runApp(const TractorApp());
}

class TractorApp extends StatelessWidget {
  const TractorApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Smart Tractor UI',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.green),
        useMaterial3: true,
      ),
      home: const HomeShell(),

      // Non-invasive overlay: keeps your routes/UI intact.
      // Uses a local, click-through overlay so it doesn't block the nav bar.
      builder: (context, child) => Stack(
        children: [
          if (child != null) child,
          const _ControllerOverlay(), // top-center, click-through, sticky name
          const _ZigmoOverlay(),      // top-right ZIGMO status chip
          // If you prefer your external indicator, replace lines above with:
          // GamepadIndicator(),
        ],
      ),
    );
  }
}

/// Central state container for the demo.
/// Keeps telemetry + joystick mock and updates them on a timer.
/// Layout: left (25%) + right (75%).
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> with SingleTickerProviderStateMixin {
  // ---- Telemetry / UI state ----
  double speedMph = 0;
  int rpm = 0;
  double batteryPct = 0.76; // 76%
  double linkQuality = 0.82; // 82%
  bool eStop = false;
  String mode = 'Field'; // Field | Road

  // Max 8 mph. 0.5 steps up to 3 mph, then 1 mph steps.
  final List<double> presets = <double>[
    0.0, 0.5, 1.0, 1.5, 2.0, 2.5, 3.0, 4.0, 5.0, 6.0, 7.0, 8.0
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

  Timer? _tick;
  final _rng = Random();

  // Listen to controller events -> mirror into our UI state
  late final VoidCallback _pressedListener;
  late final VoidCallback _connectedListener;

  // subscription to ZIGMO events + connection listener
  StreamSubscription? _zigSub;
  late final VoidCallback _zigConnListener;

  // keyboard focus node to catch 'R' key while E-STOP active
  final FocusNode _focusNode = FocusNode();

  @override
  void initState() {
    super.initState();

    // ---- Load persisted controller settings (with defaults) ----
    invertY     = ControllerStore.instance.invertY;
    deadzone    = ControllerStore.instance.deadzone;
    jsConnected = ControllerStore.instance.connected;

    // Mirror last pressed button from the service
    _pressedListener = () {
      final pressed = GamepadService.instance.lastPressed.value;
      if (pressed != null) {
        setState(() => lastButton = pressed);
      }
    };
    GamepadService.instance.lastPressed.addListener(_pressedListener);

    // Mark connected if the service has a name
_connectedListener = () {
  final name = GamepadService.instance.connectedName.value;
  final connected = name != null && name.isNotEmpty;
  if (connected != jsConnected) {
    setState(() => jsConnected = connected);
    // cannot await inside listener; do async update
    ControllerStore.instance.setConnected(jsConnected);
  }
};


    GamepadService.instance.connectedName.addListener(_connectedListener);

    // show toast when ZIGMO connects/disconnects
    _zigConnListener = () {
      final connected = ZigmoService.instance.isConnected.value;
      final name = ZigmoService.instance.portName ?? 'serial';
      _showSnack(connected ? 'ZIGMO connected ($name)' : 'ZIGMO disconnected');
    };
    ZigmoService.instance.isConnected.addListener(_zigConnListener);

    // Listen for ZIGMO key-fob events (1..4)
    _zigSub = ZigmoService.instance.events.listen((ev) {
      switch (ev.button) {
        case ZigmoButton.one:
          // Treat button 1 as E-STOP trigger (latch ON)
          if (!eStop) setState(() => eStop = true);
          setState(() => lastButton = 'FOB-1');
          break;
        case ZigmoButton.two:
          setState(() => lastButton = 'FOB-2');
          // Allow reset even when overlay is up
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
        // speed follows selected preset unless E-STOP
        final target = eStop ? 0.0 : presets[selectedPresetIdx];
        speedMph += (target - speedMph) * 0.25 + (_rng.nextDouble() - 0.5) * 0.2;
        speedMph = speedMph.clamp(0.0, 8.0).toDouble();

        rpm = (speedMph * 220 + _rng.nextInt(30)).round();
        batteryPct = max(0, batteryPct - 0.0008);

        linkQuality =
            (linkQuality + (_rng.nextDouble() - 0.5) * 0.02).clamp(0.0, 1.0).toDouble();

        // light temperature drift (bounds ~ -10..60 °C)
        tempC = (tempC + (_rng.nextDouble() - 0.5) * 0.2).clamp(-10.0, 60.0);

        // Keep axis mock for demo; let button come from real controller
        if (jsConnected && _rng.nextDouble() < 0.1) {
          axisLX = (_rng.nextDouble() * 2 - 1) * 0.2;
          axisLY = (_rng.nextDouble() * 2 - 1) * 0.2 * (invertY ? -1 : 1);
          axisRX = (_rng.nextDouble() * 2 - 1) * 0.2;
          axisRY = (_rng.nextDouble() * 2 - 1) * 0.2 * (invertY ? -1 : 1);
        }
      });
    });

    // focus will be requested in build via Focus widget
  }

  @override
  void dispose() {
    _tick?.cancel();
    GamepadService.instance.lastPressed.removeListener(_pressedListener);
    GamepadService.instance.connectedName.removeListener(_connectedListener);

    _zigSub?.cancel();
    ZigmoService.instance.isConnected.removeListener(_zigConnListener);
    ZigmoService.instance.stop();

    _focusNode.dispose();

    super.dispose();
  }

  // ---- Actions (shared callbacks passed to children) ----
  void toggleMode() => setState(() => mode = (mode == 'Field') ? 'Road' : 'Field');
  void toggleEstop() => setState(() => eStop = !eStop);

  // Nudge speed: below 3 mph -> 0.5 mph steps; at/above 3 -> 1 mph steps. Clamped to 0..8.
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
      if (d < best) { best = d; closestIdx = i; }
    }
    setState(() => selectedPresetIdx = closestIdx);
  }

  void nextPreset() => setState(() => selectedPresetIdx = (selectedPresetIdx + 1) % presets.length);
  void flipCamera() => setState(() => frontCam = !frontCam);

  void boostLink() => setState(() {
    linkQuality = (linkQuality + 0.1).clamp(0.0, 1.0).toDouble();
  });
  void dropLink() => setState(() {
    linkQuality = (linkQuality - 0.1).clamp(0.0, 1.0).toDouble();
  });

  // controller config
  void setJsConnected(bool v) {
    setState(() => jsConnected = v);
    ControllerStore.instance.setConnected(v);
  }
  void setInvertY(bool v) {
    setState(() => invertY = v);
    ControllerStore.instance.setInvertY(v);
  }
  void setDeadzone(double v) {
    setState(() => deadzone = v);
    ControllerStore.instance.setDeadzone(v);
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
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Reset')),
        ],
      ),
    );
    if (ok == true) {
      setState(() => eStop = false);
      _showSnack('E-STOP cleared');
    }
  }

  // Raw keyboard so "R" works during E-STOP overlay
  KeyEventResult _onRawKey(FocusNode node, RawKeyEvent evt) {
    if (eStop && evt is RawKeyDownEvent) {
      if (evt.logicalKey == LogicalKeyboardKey.keyR) {
        _confirmResetEstop();
        return KeyEventResult.handled;
      }
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    // Map joystick LY to steering degrees for the left compass widget
    final double steerRange = (mode == 'Road') ? 45.0 : 90.0;
    final double frontSteerDeg = axisLY * steerRange;
    final double? rearSteerDeg = (mode == 'Field') ? -(axisLY * 90.0) : null;

    return Focus(
      focusNode: _focusNode,
      autofocus: true,
      onKey: _onRawKey,
      child: Scaffold(
        // Top navigation/app bar
        appBar: PreferredSize(
          preferredSize: const Size.fromHeight(56),
          child: NavigationBarApp(
            linkPct: (linkQuality * 100).round(),
            batteryPct: (batteryPct * 100).round(),
            mode: mode,
            onToggleMode: toggleMode,
            jsConnected: jsConnected,

            // OPEN CONFIG SHEET
            onOpenController: _openControllerConfig,

            // STATE SYNC — persist when toggled
            onToggleControllerConnection: () {
              setState(() => jsConnected = !jsConnected);
              ControllerStore.instance.setConnected(jsConnected);
            },
            onSetControllerConnected: (v) {
              setState(() => jsConnected = v);
              ControllerStore.instance.setConnected(v);
            },
          ),
        ),

        body: Stack(
          children: [
            // Main content (blocked when eStop = true)
            IgnorePointer(
              ignoring: eStop,
              child: LayoutBuilder(
                builder: (context, c) {
                  final isWide = c.maxWidth >= 900;

                  // On very narrow screens we’ll stack; otherwise 25% / 75% split
                  if (!isWide) {
                    return ListView(
                      padding: const EdgeInsets.all(16),
                      children: [
                        _card(LeftBody(
                          speedMph: speedMph,
                          linkQuality: linkQuality,
                          selectedPreset: presets[selectedPresetIdx].round(),
                          tempC: tempC,
                          // NEW steering props
                          mode: mode,
                          frontSteerDeg: frontSteerDeg,
                          rearSteerDeg: rearSteerDeg,
                          isSteering: false,
                          teamImage: null,
                          imageCaption: 'Team — Field test day',
                        )),
                        const SizedBox(height: 16),
                        _card(RightBody(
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

                          // keep nav dot & HomeShell in sync if changed in RightBody
                          onSetControllerConnected: setJsConnected,
                        )),
                      ],
                    );
                  }

                  // Wide: dashboard split (25% / 75%)
                  return Padding(
                    padding: const EdgeInsets.all(16),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // LEFT 25%
                        Expanded(
                          flex: 1, // 1 of 4 total
                          child: _card(LeftBody(
                            speedMph: speedMph,
                            linkQuality: linkQuality,
                            selectedPreset: presets[selectedPresetIdx].round(),
                            tempC: tempC,
                            // NEW steering props
                            mode: mode,
                            frontSteerDeg: frontSteerDeg,
                            rearSteerDeg: rearSteerDeg,
                            isSteering: false,
                            teamImage: null, // replace with AssetImage when ready
                            imageCaption: 'Team — Field test day',
                          )),
                        ),
                        const SizedBox(width: 16),
                        // RIGHT 75%
                        Expanded(
                          flex: 3, // 3 of 4 total
                          child: _card(RightBody(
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

                            // keep nav dot & HomeShell in sync if changed in RightBody
                            onSetControllerConnected: setJsConnected,
                          )),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),

            // ====== FULL-SCREEN E-STOP OVERLAY ======
            if (eStop) Positioned.fill(child: _EstopOverlay(onReset: _confirmResetEstop)),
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

  // Scrollable + resizable controller config sheet (prevents bottom overflow)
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
                    setModal(() => jsConnected = !jsConnected);
                    setState(() {}); // reflect in shell + bodies
                    await ControllerStore.instance.setConnected(jsConnected); // persist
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
                          const Text('Controller Settings',
                              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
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
                          const Text('Profile:', style: TextStyle(fontWeight: FontWeight.w600)),
                          const SizedBox(width: 12),
                          DropdownButton<String>(
                            value: 'PS5 (DualSense)',
                            items: const [
                              DropdownMenuItem(value: 'PS5 (DualSense)', child: Text('PS5 (DualSense)')),
                              DropdownMenuItem(value: 'Xbox', child: Text('Xbox')),
                            ],
                            onChanged: (_) {
                              // Optional: persist profile if you expose it in ControllerStore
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
                                  await ControllerStore.instance.setInvertY(v); // persist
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
                                await ControllerStore.instance.setDeadzone(v); // persist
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

/// Full-screen overlay shown when E-STOP is active.
/// Contains its own Reset button that calls onReset().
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
                      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                    ),
                    icon: const Icon(Icons.restart_alt, color: Colors.white),
                    label: const Text('Reset E-STOP', style: TextStyle(color: Colors.white, fontSize: 18)),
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

/// Click-through controller status chip (top-center) with sticky name.
/// Lives only in main.dart to avoid changing your other files.
class _ControllerOverlay extends StatefulWidget {
  const _ControllerOverlay();

  @override
  State<_ControllerOverlay> createState() => _ControllerOverlayState();
}

class _ControllerOverlayState extends State<_ControllerOverlay> {
  String? _lastName;
  DateTime _lastActivity = DateTime.fromMillisecondsSinceEpoch(0);

  // how long we wait before showing "Waiting..."
  static const Duration _idleBeforeWaiting = Duration(seconds: 5);

  @override
  void initState() {
    super.initState();
    // Seed with any current values
    _lastName = GamepadService.instance.connectedName.value;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return IgnorePointer(
      ignoring: true, // click-through so navbar stays clickable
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
                  // Name / Waiting label with sticky behavior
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
                          final idle = DateTime.now().difference(_lastActivity) > _idleBeforeWaiting;
                          final showWaiting = (_lastName == null || _lastName!.isEmpty) && idle;
                          final display = showWaiting ? 'Waiting for controller…' : (_lastName ?? 'Controller');

                          return Text(
                            display,
                            style: TextStyle(
                              color: showWaiting ? scheme.onSurfaceVariant : scheme.onSurface,
                              fontWeight: FontWeight.w600),
                          );
                        },
                      );
                    },
                  ),
                  const SizedBox(width: 12),
                  // Last button pressed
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

/// Small status chip for the ZIGMO serial device, placed between
/// the controller overlay and the right-side icons to avoid back button.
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
      ignoring: true, // never block taps
      child: Align(
        // Slightly right of top-center, below the controller chip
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
