// lib/right_body.dart
import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';

// ✅ keep ONLY ONE of these, and this is the right one since both files are in lib/
import 'controller_setup.dart';

// ✅ NEW: TractorLink (you asked to generate this)
import 'tractor_link.dart';

class RightBody extends StatelessWidget {
  // Telemetry & UI
  final double speedMph;
  final int rpm;
  final double linkQuality; // 0..1
  final double batteryPct; // 0..1
  final bool eStop;
  final String mode;

  // NOTE: now doubles to allow 0.5 steps
  final List<double> presets;
  final int selectedPresetIdx;
  final bool frontCam;

  // Controller (mock/live later)
  final bool jsConnected;
  final String lastButton;
  final double axisLX, axisLY, axisRX, axisRY;

  // Actions
  final VoidCallback onFlipCamera;
  final VoidCallback onToggleEstop;
  final void Function(double delta) onNudgeSpeed;
  final VoidCallback onNextPreset;
  final VoidCallback onBoost;
  final VoidCallback onDrop;

  // optional upward setter to sync app-level connection state
  final ValueChanged<bool>? onSetControllerConnected;

  const RightBody({
    super.key,
    required this.speedMph,
    required this.rpm,
    required this.linkQuality,
    required this.batteryPct,
    required this.eStop,
    required this.mode,
    required this.presets, // <-- List<double>
    required this.selectedPresetIdx,
    required this.frontCam,
    required this.jsConnected,
    required this.lastButton,
    required this.axisLX,
    required this.axisLY,
    required this.axisRX,
    required this.axisRY,
    required this.onFlipCamera,
    required this.onToggleEstop,
    required this.onNudgeSpeed,
    required this.onNextPreset,
    required this.onBoost,
    required this.onDrop,
    this.onSetControllerConnected,
  });

  @override
  Widget build(BuildContext context) {
    // ✅ Bridge: publish latest control state (throttled, safe, no UI change)
    return _TractorLinkBridge(
      jsConnected: jsConnected,
      eStop: eStop,
      mode: mode,
      speedTargetMph: presets[selectedPresetIdx],
      axisLX: axisLX,
      axisLY: axisLY,
      axisRX: axisRX,
      axisRY: axisRY,
      child: LayoutBuilder(
        builder: (context, c) {
          // On short heights, let the whole panel scroll to avoid bottom overflow.
          if (c.maxHeight.isFinite && c.maxHeight < 720) {
            return ListView(
              padding: EdgeInsets.zero,
              children: [
                // Camera
                SizedBox(
                  height: max(280, c.maxHeight * 0.45),
                  child: Padding(
                    padding: const EdgeInsets.all(6.0),
                    child: _CameraTileLarge(
                      front: frontCam,
                      onFlip: onFlipCamera,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                // Controls
                SizedBox(
                  height: max(220, c.maxHeight * 0.32),
                  child: _ControlsTile(
                    mode: mode,
                    linkQuality: linkQuality,
                    batteryPct: batteryPct,
                    eStop: eStop,
                    presets: presets,
                    selectedPresetIdx: selectedPresetIdx,
                    onToggleEstop: onToggleEstop,
                    onNudgeSpeed: onNudgeSpeed,
                    onNextPreset: onNextPreset,
                    onBoost: onBoost,
                    onDrop: onDrop,
                  ),
                ),
                const SizedBox(height: 12),
                // Controller status
                SizedBox(
                  height: max(180, c.maxHeight * 0.26),
                  child: _QuickControllerStatus(
                    initialConnected: jsConnected,
                    lastButton: lastButton,
                    axisLX: axisLX,
                    axisLY: axisLY,
                    axisRX: axisRX,
                    axisRY: axisRY,
                    onSetConnected: onSetControllerConnected,
                  ),
                ),
              ],
            );
          }

          // Normal / tall screens: flex layout (no overflow)
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Big camera
              Expanded(
                flex: 12,
                child: Padding(
                  padding: const EdgeInsets.all(6.0),
                  child: _CameraTileLarge(
                    front: frontCam,
                    onFlip: onFlipCamera,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              // Controls
              Expanded(
                flex: 8,
                child: _ControlsTile(
                  mode: mode,
                  linkQuality: linkQuality,
                  batteryPct: batteryPct,
                  eStop: eStop,
                  presets: presets,
                  selectedPresetIdx: selectedPresetIdx,
                  onToggleEstop: onToggleEstop,
                  onNudgeSpeed: onNudgeSpeed,
                  onNextPreset: onNextPreset,
                  onBoost: onBoost,
                  onDrop: onDrop,
                ),
              ),
              const SizedBox(height: 12),
              // Controller status
              Expanded(
                flex: 6,
                child: _QuickControllerStatus(
                  initialConnected: jsConnected,
                  lastButton: lastButton,
                  axisLX: axisLX,
                  axisLY: axisLY,
                  axisRX: axisRX,
                  axisRY: axisRY,
                  onSetConnected: onSetControllerConnected,
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// ✅ Publishes control state to TractorLink (throttled).
/// Keeps your UI structure unchanged; this is just a "pipe" out.
class _TractorLinkBridge extends StatefulWidget {
  final Widget child;

  final bool jsConnected;
  final bool eStop;
  final String mode;
  final double speedTargetMph;

  final double axisLX, axisLY, axisRX, axisRY;

  const _TractorLinkBridge({
    required this.child,
    required this.jsConnected,
    required this.eStop,
    required this.mode,
    required this.speedTargetMph,
    required this.axisLX,
    required this.axisLY,
    required this.axisRX,
    required this.axisRY,
  });

  @override
  State<_TractorLinkBridge> createState() => _TractorLinkBridgeState();
}

class _TractorLinkBridgeState extends State<_TractorLinkBridge> {
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    _schedulePublish();
  }

  @override
  void didUpdateWidget(covariant _TractorLinkBridge oldWidget) {
    super.didUpdateWidget(oldWidget);

    final changed =
        oldWidget.jsConnected != widget.jsConnected ||
        oldWidget.eStop != widget.eStop ||
        oldWidget.mode != widget.mode ||
        oldWidget.speedTargetMph != widget.speedTargetMph ||
        oldWidget.axisLX != widget.axisLX ||
        oldWidget.axisLY != widget.axisLY ||
        oldWidget.axisRX != widget.axisRX ||
        oldWidget.axisRY != widget.axisRY;

    if (changed) _schedulePublish();
  }

  void _schedulePublish() {
    _debounce?.cancel();

    // throttle to avoid spamming when axes update fast
    _debounce = Timer(const Duration(milliseconds: 60), () {
      // Safety: if E-STOP => force speed 0
      final safeSpeed = widget.eStop ? 0.0 : widget.speedTargetMph;

      TractorLink.instance.publishControl(
        TractorControl(
          tsMs: DateTime.now().millisecondsSinceEpoch,
          connected: widget.jsConnected,
          eStop: widget.eStop,
          mode: widget.mode,
          speedTargetMph: safeSpeed,
          axisLX: widget.axisLX,
          axisLY: widget.axisLY,
          axisRX: widget.axisRX,
          axisRY: widget.axisRY,
        ),
      );
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

// =================== Controls Tile ===================

class _ControlsTile extends StatelessWidget {
  final String mode;
  final double linkQuality; // 0..1
  final double batteryPct; // 0..1
  final bool eStop;

  // NOTE: now doubles
  final List<double> presets;
  final int selectedPresetIdx;

  final VoidCallback onToggleEstop;
  final void Function(double delta) onNudgeSpeed;
  final VoidCallback onNextPreset;
  final VoidCallback onBoost;
  final VoidCallback onDrop;

  const _ControlsTile({
    required this.mode,
    required this.linkQuality,
    required this.batteryPct,
    required this.eStop,
    required this.presets,
    required this.selectedPresetIdx,
    required this.onToggleEstop,
    required this.onNudgeSpeed,
    required this.onNextPreset,
    required this.onBoost,
    required this.onDrop,
  });

  String _fmt(double v) => (v % 1 == 0) ? v.toStringAsFixed(0) : v.toStringAsFixed(1);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final double currentTarget = presets[selectedPresetIdx];
    final double step = currentTarget < 3.0 ? 0.5 : 1.0; // matches your stepping rule

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(Icons.tune, size: 24, color: scheme.primary),
            const SizedBox(width: 8),
            const Text('Controls',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
            const Spacer(),
            // small glance: link + battery
            Row(
              children: [
                const Icon(Icons.settings_input_antenna, size: 18),
                const SizedBox(width: 4),
                Text('${(linkQuality * 100).round()}%'),
                const SizedBox(width: 10),
                const Icon(Icons.battery_full, size: 18),
                const SizedBox(width: 4),
                Text('${(batteryPct * 100).round()}%'),
              ],
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: eStop ? null : () => onNudgeSpeed(-step),
                icon: const Icon(Icons.remove),
                label: Text('–${_fmt(step)} mph'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: FilledButton.icon(
                onPressed: eStop ? null : () => onNudgeSpeed(step),
                icon: const Icon(Icons.add),
                label: Text('+${_fmt(step)} mph'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: null, // ✅ was {}, disable (mode changes come from nav / actions)
                icon: const Icon(Icons.swap_horiz),
                label: Text('Mode: $mode'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: eStop ? null : onNextPreset,
                icon: const Icon(Icons.speed),
                label: Text('Next Preset (${_fmt(presets[selectedPresetIdx])} mph)'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        FilledButton.tonalIcon(
          onPressed: onToggleEstop,
          icon: const Icon(Icons.emergency),
          label: Text(eStop ? 'Reset E-STOP' : 'Activate E-STOP'),
          style: FilledButton.styleFrom(
            backgroundColor: eStop ? Colors.red.shade100 : null,
            foregroundColor: eStop ? Colors.red.shade900 : null,
          ),
        ),
        const SizedBox(height: 16),
        // Boost/Drop (mock)
        Row(
          children: [
            Expanded(
              child: ElevatedButton.icon(
                onPressed: onBoost,
                icon: const Icon(Icons.wifi_tethering),
                label: const Text('Boost (mock)'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: onDrop,
                icon: const Icon(Icons.wifi_off),
                label: const Text('Drop (mock)'),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

// =================== Controller Status ===================

class _QuickControllerStatus extends StatefulWidget {
  final bool initialConnected;
  final String lastButton;
  final double axisLX, axisLY, axisRX, axisRY;

  // optional upward setter to sync main.dart
  final ValueChanged<bool>? onSetConnected;

  const _QuickControllerStatus({
    required this.initialConnected,
    required this.lastButton,
    required this.axisLX,
    required this.axisLY,
    required this.axisRX,
    required this.axisRY,
    this.onSetConnected,
  });

  @override
  State<_QuickControllerStatus> createState() => _QuickControllerStatusState();
}

class _QuickControllerStatusState extends State<_QuickControllerStatus> {
  bool _localConnected = false;
  Map<String, String> _mapping = const {};

  @override
  void initState() {
    super.initState();
    _localConnected = widget.initialConnected;
  }

  @override
  void didUpdateWidget(covariant _QuickControllerStatus oldWidget) {
    super.didUpdateWidget(oldWidget);
    // If parent flipped connection externally, reflect it here.
    if (oldWidget.initialConnected != widget.initialConnected) {
      _localConnected = widget.initialConnected;
    }
  }

  @override
  Widget build(BuildContext context) {
    final connectedColor = _localConnected ? Colors.green : Colors.red;

    // 🔑 Make this whole panel scrollable inside its given height
    return LayoutBuilder(
      builder: (context, constraints) {
        final children = <Widget>[
          Row(
            children: [
              Icon(Icons.videogame_asset,
                  color: Theme.of(context).colorScheme.primary),
              const SizedBox(width: 8),
              const Text(
                'Controller',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
              ),
              const Spacer(),
              Icon(_localConnected ? Icons.check_circle : Icons.cancel,
                  color: connectedColor),
              const SizedBox(width: 6),
              Text(_localConnected ? 'Connected' : 'Not connected'),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(child: _stickBar('LX', widget.axisLX)),
              const SizedBox(width: 8),
              Expanded(child: _stickBar('LY', widget.axisLY)),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(child: _stickBar('RX', widget.axisRX)),
              const SizedBox(width: 8),
              Expanded(child: _stickBar('RY', widget.axisRY)),
            ],
          ),
          const SizedBox(height: 8),
          Text('Last button: ${widget.lastButton}'),
          const SizedBox(height: 8),
          ValueListenableBuilder<bool>(
            valueListenable: TractorLink.instance.isConnected,
            builder: (context, ok, _) {
              final color = ok ? Colors.green : Colors.orange;
              return Row(
                children: [
                  Icon(Icons.link, color: color, size: 18),
                  const SizedBox(width: 6),
                  Text(ok ? 'TractorLink: connected' : 'TractorLink: idle'),
                ],
              );
            },
          ),
          const SizedBox(height: 8),
        ];

        // Mapping chips – scrollable region so they never cause overflow
        if (_mapping.isNotEmpty) {
          children.addAll([
            const SizedBox(height: 4),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 140),
              child: SingleChildScrollView(
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: _mapping.entries.map((e) {
                    return Chip(
                      label: Text('${e.key} → ${e.value}'),
                      visualDensity: VisualDensity.compact,
                    );
                  }).toList(),
                ),
              ),
            ),
            const SizedBox(height: 4),
          ]);
        }

        // Configure button pinned at bottom of content
        children.add(
          Align(
            alignment: Alignment.centerRight,
            child: OutlinedButton.icon(
              icon: const Icon(Icons.tune),
              label: const Text('Configure'),
              onPressed: () async {
                final result = await showModalBottomSheet(
                  context: context,
                  isScrollControlled: true,
                  useSafeArea: true,
                  shape: const RoundedRectangleBorder(
                    borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
                  ),
                  builder: (ctx) => const ControllerSetupSheet(),
                );

                if (!mounted) return;
                if (result == null) return;

                bool connected = _localConnected;
                Map<String, String> mapping = _mapping;

                try {
                  if (result is Map) {
                    // Expecting: { 'connected': bool, 'mapping': Map<String,String> }
                    connected = (result['connected'] as bool?) ?? _localConnected;
                    final m = result['mapping'];
                    if (m is Map) {
                      mapping =
                          m.map((k, v) => MapEntry(k.toString(), v.toString()));
                    }
                  } else {
                    // Duck-typing for a class with .connected and .mapping
                    final c = (result as dynamic).connected;
                    final m = (result as dynamic).mapping;
                    if (c is bool) connected = c;
                    if (m is Map<String, String>) mapping = m;
                  }
                } catch (_) {
                  // ignore parse errors, keep previous
                }

                setState(() {
                  _localConnected = connected;
                  _mapping = mapping;
                });

                // propagate upward if provided (keeps nav dot & HomeShell in sync)
                widget.onSetConnected?.call(connected);

                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      connected
                          ? 'Controller settings saved.'
                          : 'Controller disconnected.',
                    ),
                    duration: const Duration(seconds: 2),
                  ),
                );
              },
            ),
          ),
        );

        return SingleChildScrollView(
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: children,
            ),
          ),
        );
      },
    );
  }

  Widget _stickBar(String label, double v) {
    final pct = ((v + 1) / 2).clamp(0.0, 1.0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label),
        const SizedBox(height: 4),
        LinearProgressIndicator(value: pct),
      ],
    );
  }
}

// =================== Camera (Large) ===================

class _CameraTileLarge extends StatefulWidget {
  final bool front;
  final VoidCallback onFlip;

  const _CameraTileLarge({required this.front, required this.onFlip});

  @override
  State<_CameraTileLarge> createState() => _CameraTileLargeState();
}

class _CameraTileLargeState extends State<_CameraTileLarge> {
  /// Aspect ratio selector. true = 16:9, false = 4:3
  bool wide169 = true;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: Stack(
        children: [
          // Aspect ratio area with nice animation + hero
          AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeInOut,
            child: Hero(
              tag: 'cameraHero',
              child: _AspectCameraSurface(
                ratio: wide169 ? (16 / 9) : (4 / 3),
                front: widget.front,
                onFlip: widget.onFlip,
              ),
            ),
          ),
          // Top controls bar (ratio + fullscreen)
          Positioned(
            left: 8,
            right: 8,
            top: 8,
            child: Row(
              children: [
                SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment<bool>(value: false, label: Text('4:3')),
                    ButtonSegment<bool>(value: true, label: Text('16:9')),
                  ],
                  selected: {wide169},
                  onSelectionChanged: (s) => setState(() => wide169 = s.first),
                ),
                const Spacer(),
                FilledButton.tonalIcon(
                  icon: const Icon(Icons.fullscreen),
                  label: const Text('Fullscreen'),
                  onPressed: () => _openFullscreen(context),
                ),
              ],
            ),
          ),
          // Subtle border
          Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  border: Border.all(color: scheme.outlineVariant, width: 1),
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _openFullscreen(BuildContext context) {
    Navigator.of(context).push(PageRouteBuilder(
      opaque: false,
      barrierColor: Colors.black.withValues(alpha: 0.7),
      transitionsBuilder: (ctx, a, _, child) {
        return FadeTransition(opacity: a, child: child);
      },
      pageBuilder: (ctx, a1, a2) {
        bool wide = wide169;
        return Scaffold(
          backgroundColor: Colors.black.withValues(alpha: 0.86),
          body: SafeArea(
            child: Stack(
              children: [
                Center(
                  child: Hero(
                    tag: 'cameraHero',
                    child: _AspectCameraSurface(
                      ratio: wide ? (16 / 9) : (4 / 3),
                      front: widget.front,
                      onFlip: widget.onFlip,
                      big: true,
                    ),
                  ),
                ),
                Positioned(
                  top: 12,
                  right: 12,
                  child: FilledButton.tonalIcon(
                    onPressed: () => Navigator.pop(ctx),
                    icon: const Icon(Icons.fullscreen_exit),
                    label: const Text('Exit'),
                  ),
                ),
                Positioned(
                  top: 12,
                  left: 12,
                  child: SegmentedButton<bool>(
                    segments: const [
                      ButtonSegment<bool>(value: false, label: Text('4:3')),
                      ButtonSegment<bool>(value: true, label: Text('16:9')),
                    ],
                    selected: {wide},
                    onSelectionChanged: (s) {
                      setState(() => wide169 = s.first);
                      wide = s.first;
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    ));
  }
}

class _AspectCameraSurface extends StatelessWidget {
  final double ratio;
  final bool front;
  final VoidCallback onFlip;
  final bool big; // for fullscreen

  const _AspectCameraSurface({
    required this.ratio,
    required this.front,
    required this.onFlip,
    this.big = false,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: AspectRatio(
        aspectRatio: ratio,
        child: _DemoCameraCard(front: front, onFlip: onFlip),
      ),
    );
  }
}

// Core demo card used inside aspect-ratio surface
class _DemoCameraCard extends StatefulWidget {
  final bool front;
  final VoidCallback onFlip;
  const _DemoCameraCard({required this.front, required this.onFlip});

  @override
  State<_DemoCameraCard> createState() => _DemoCameraCardState();
}

class _DemoCameraCardState extends State<_DemoCameraCard>
    with SingleTickerProviderStateMixin {
  late AnimationController _ctrl;
  late Animation<double> _flip;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 400),
    );
    _flip = Tween<double>(begin: 0, end: 1).animate(
      CurvedAnimation(parent: _ctrl, curve: Curves.easeInOutCubic),
    );
  }

  @override
  void didUpdateWidget(covariant _DemoCameraCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.front != widget.front) {
      _ctrl.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Stack(
      children: [
        // 3D flip content
        AnimatedBuilder(
          animation: _flip,
          builder: (context, _) {
            final showingFront =
                _flip.value < 0.5 ? widget.front : !widget.front;
            final t = _flip.value;
            final angle = t * pi; // 0..π

            return Transform(
              alignment: Alignment.center,
              transform: Matrix4.identity()
                ..setEntry(3, 2, 0.0015) // perspective
                ..rotateY(angle),
              child: _CameraFace(
                label: showingFront ? 'FRONT' : 'BACK',
                bg: showingFront
                    ? scheme.surfaceContainerHigh
                    : scheme.secondaryContainer,
                accent: showingFront ? scheme.primary : scheme.secondary,
              ),
            );
          },
        ),

        // Scanlines shimmer overlay
        const _ScanlinesOverlay(),

        // Flip button (top-right)
        Positioned(
          right: 8,
          top: 8,
          child: FilledButton.tonalIcon(
            style: FilledButton.styleFrom(
              shape: const StadiumBorder(),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            ),
            onPressed: widget.onFlip,
            icon: const Icon(Icons.flip_camera_android),
            label: Text(widget.front ? 'Flip to Back' : 'Flip to Front'),
          ),
        ),

        // Small status chip (bottom-left)
        Positioned(
          left: 8,
          bottom: 8,
          child: Chip(
            avatar: const Icon(Icons.videocam, size: 16),
            label:
                Text(widget.front ? 'Front camera (demo)' : 'Rear camera (demo)'),
          ),
        ),
      ],
    );
  }
}

class _CameraFace extends StatelessWidget {
  final String label;
  final Color bg;
  final Color accent;
  const _CameraFace(
      {required this.label, required this.bg, required this.accent});

  @override
  Widget build(BuildContext context) {
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: accent.withValues(alpha: 0.25), width: 1.2),
        boxShadow: [
          BoxShadow(
            color: accent.withValues(alpha: 0.15),
            blurRadius: 18,
            spreadRadius: 2,
          )
        ],
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          // Subtle gradient (like a screen)
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                stops: const [0.0, 0.6, 1.0],
                colors: [
                  accent.withValues(alpha: 0.10),
                  accent.withValues(alpha: 0.03),
                  accent.withValues(alpha: 0.12),
                ],
              ),
            ),
          ),
          // Center text
          Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.videocam,
                    size: 42, color: accent.withValues(alpha: 0.9)),
                const SizedBox(height: 6),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 28,
                    letterSpacing: 2,
                    fontWeight: FontWeight.bold,
                    color: accent.withValues(alpha: 0.95),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Demo feed (transmitter later)',
                  style: TextStyle(
                    color: accent.withValues(alpha: 0.7),
                  ),
                )
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ScanlinesOverlay extends StatefulWidget {
  const _ScanlinesOverlay();

  @override
  State<_ScanlinesOverlay> createState() => _ScanlinesOverlayState();
}

class _ScanlinesOverlayState extends State<_ScanlinesOverlay>
    with SingleTickerProviderStateMixin {
  late AnimationController _a;

  @override
  void initState() {
    super.initState();
    _a = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 3),
    )..repeat();
  }

  @override
  void dispose() {
    _a.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: AnimatedBuilder(
        animation: _a,
        builder: (context, _) {
          return CustomPaint(
            painter: _ScanlinesPainter(shift: _a.value),
            size: Size.infinite,
          );
        },
      ),
    );
  }
}

class _ScanlinesPainter extends CustomPainter {
  final double shift; // 0..1
  _ScanlinesPainter({required this.shift});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.black.withValues(alpha: 0.06)
      ..strokeWidth = 1;

    // Horizontal scanlines moving slowly
    const spacing = 6.0;
    final offset = shift * spacing * 10; // move
    for (double y = -offset; y < size.height + spacing; y += spacing) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }

    // Soft vignette
    final vignette = Paint()
      ..shader = RadialGradient(
        colors: [
          Colors.transparent,
          Colors.black.withValues(alpha: 0.08),
        ],
        stops: const [0.7, 1.0],
      ).createShader(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, vignette);
  }

  @override
  bool shouldRepaint(covariant _ScanlinesPainter oldDelegate) =>
      oldDelegate.shift != shift;
}
