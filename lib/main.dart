import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';

void main() {
  runApp(const TractorApp());
}

class TractorApp extends StatelessWidget {
  const TractorApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Smart Tractor UI Demo',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.green),
        useMaterial3: true,
      ),
      home: const DashboardScreen(),
    );
  }
}

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen>
    with SingleTickerProviderStateMixin {
  // Mock telemetry state
  double speedMph = 0; // live speed
  int rpm = 0;
  double batteryPct = 0.76; // 76%
  double linkQuality = 0.82; // 82%
  bool eStop = false;
  String mode = 'Field'; // Field | Road

  // Speed presets
  final List<int> presets = [2, 5, 8, 12, 15];
  int selectedPresetIdx = 1; // default: 5 mph

  // Demo "camera" state
  bool _front = true;

  Timer? _tick;
  final _rng = Random();

  @override
  void initState() {
    super.initState();
    // Simulate telemetry updates every 300 ms
    _tick = Timer.periodic(const Duration(milliseconds: 300), (_) {
      if (mounted) {
        setState(() {
          // Simulate speed drifting toward selected preset unless E-STOP
          final target = eStop ? 0.0 : presets[selectedPresetIdx].toDouble();
          speedMph += (target - speedMph) * 0.25 + (_rng.nextDouble() - 0.5) * 0.2;
          speedMph = speedMph.clamp(0.0, 20.0).toDouble();

          // RPM roughly proportional to speed
          rpm = (speedMph * 220 + _rng.nextInt(30)).round();

          // Slight battery drain
          batteryPct = max(0, batteryPct - 0.0008);

          // Link quality jitter
          linkQuality =
              (linkQuality + (_rng.nextDouble() - 0.5) * 0.02).clamp(0.0, 1.0).toDouble();
        });
      }
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final app = Scaffold(
      appBar: AppBar(
        title: const Text('Smart Tractor'),
        actions: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(
              children: [
                const Icon(Icons.network_check),
                const SizedBox(width: 6),
                Text('${(linkQuality * 100).round()}%'),
                const SizedBox(width: 12),
                const Icon(Icons.battery_full),
                const SizedBox(width: 6),
                Text('${(batteryPct * 100).round()}%'),
                const SizedBox(width: 12),
                ModeChip(mode: mode, onTap: _toggleMode),
                const SizedBox(width: 8),
              ],
            ),
          )
        ],
      ),
      body: LayoutBuilder(
        builder: (context, c) {
          final isWide = c.maxWidth > 900;

          // Order so the camera tile sits visually central on wide screens
          final tiles = <Widget>[
            _card(_speedTile()),
            _card(_batteryTile()),
            _card(_cameraTile()),   // <— demo camera in the middle group
            _card(_linkTile()),
            _card(_rpmTile()),
            _card(_controlsTile()), // E-STOP button is inside Controls now
          ];

          return Stack(
            children: [
              Padding(
                padding: const EdgeInsets.all(16.0),
                child: GridView.count(
                  crossAxisCount: isWide ? 3 : 1,
                  childAspectRatio: isWide ? 1.3 : 1.7,
                  mainAxisSpacing: 16,
                  crossAxisSpacing: 16,
                  children: tiles,
                ),
              ),
              // Red warning overlay when E-STOP active
              if (eStop)
                Positioned.fill(
                  child: IgnorePointer(
                    ignoring: false,
                    child: Container(
                      color: Colors.red.withOpacity(0.84),
                      child: Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.warning_rounded,
                                size: 96, color: Colors.white),
                            const SizedBox(height: 16),
                            const Text(
                              'E-STOP ACTIVE',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 36,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const SizedBox(height: 12),
                            FilledButton(
                              style: FilledButton.styleFrom(
                                backgroundColor: Colors.white,
                                foregroundColor: Colors.red,
                              ),
                              onPressed: _toggleEstop,
                              child: const Text('RESET E-STOP'),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );

    return app;
  }

  Widget _card(Widget child) {
    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(padding: const EdgeInsets.all(16), child: child),
    );
  }

  Widget _speedTile() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(Icons.speed, size: 24, color: Theme.of(context).colorScheme.primary),
            const SizedBox(width: 8),
            const Text('Speed', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
            const Spacer(),
            Chip(label: Text(mode)),
          ],
        ),
        const Spacer(),
        Center(
          child: FittedBox(
            child: Text(
              speedMph.toStringAsFixed(1),
              style: const TextStyle(fontSize: 96, fontWeight: FontWeight.bold, height: 1),
            ),
          ),
        ),
        const SizedBox(height: 4),
        const Center(child: Text('mph', style: TextStyle(fontSize: 18))),
        const Spacer(),
        Wrap(
          spacing: 8,
          children: List.generate(presets.length, (i) {
            final v = presets[i];
            final selected = i == selectedPresetIdx;
            return ChoiceChip(
              label: Text('$v mph'),
              selected: selected,
              onSelected: (_) => setState(() => selectedPresetIdx = i),
            );
          }),
        )
      ],
    );
  }

  Widget _batteryTile() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(Icons.battery_charging_full,
                size: 24, color: Theme.of(context).colorScheme.primary),
            const SizedBox(width: 8),
            const Text('Battery', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
            const Spacer(),
            Text('${(batteryPct * 100).round()}%'),
          ],
        ),
        const SizedBox(height: 16),
        Expanded(
          child: Center(
            child: SizedBox(
              width: 140,
              height: 140,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  CircularProgressIndicator(value: batteryPct, strokeWidth: 10),
                  Text('${(batteryPct * 100).round()}%'),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text('Estimated range: ${(batteryPct * 4).toStringAsFixed(1)} h',
            style: const TextStyle(fontSize: 14)),
      ],
    );
  }

  Widget _linkTile() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(Icons.settings_input_antenna,
                size: 24, color: Theme.of(context).colorScheme.primary),
            const SizedBox(width: 8),
            const Text('Link Status', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
            const Spacer(),
            Text('${(linkQuality * 100).round()}%'),
          ],
        ),
        const SizedBox(height: 16),
        LinearProgressIndicator(value: linkQuality),
        const SizedBox(height: 8),
        Text(linkQuality > 0.7
            ? 'Good connection'
            : (linkQuality > 0.4 ? 'Fair connection' : 'Weak connection')),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          children: [
            ElevatedButton.icon(
              onPressed: () =>
                  setState(() => linkQuality = (linkQuality + 0.1).clamp(0.0, 1.0).toDouble()),
              icon: const Icon(Icons.wifi_tethering),
              label: const Text('Boost (mock)'),
            ),
            OutlinedButton.icon(
              onPressed: () =>
                  setState(() => linkQuality = (linkQuality - 0.1).clamp(0.0, 1.0).toDouble()),
              icon: const Icon(Icons.wifi_off),
              label: const Text('Drop (mock)'),
            ),
          ],
        )
      ],
    );
  }

  Widget _rpmTile() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(Icons.rotate_right, size: 24, color: Theme.of(context).colorScheme.primary),
            const SizedBox(width: 8),
            const Text('RPM', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
          ],
        ),
        const Spacer(),
        Center(
          child: FittedBox(
            child: Text(
              '$rpm',
              style: const TextStyle(fontSize: 72, fontWeight: FontWeight.bold, height: 1),
            ),
          ),
        ),
        const SizedBox(height: 4),
        const Center(child: Text('wheel avg')),
        const Spacer(),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => setState(() => rpm = max(0, rpm - 50)),
                icon: const Icon(Icons.remove),
                label: const Text('–50 (mock)'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => setState(() => rpm += 50),
                icon: const Icon(Icons.add),
                label: const Text('+50 (mock)'),
              ),
            ),
          ],
        )
      ],
    );
  }

  Widget _controlsTile() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(Icons.tune, size: 24, color: Theme.of(context).colorScheme.primary),
            const SizedBox(width: 8),
            const Text('Controls', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: eStop ? null : () => _nudgeSpeed(-0.5),
                icon: const Icon(Icons.remove),
                label: const Text('–0.5 mph'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: FilledButton.icon(
                onPressed: eStop ? null : () => _nudgeSpeed(0.5),
                icon: const Icon(Icons.add),
                label: const Text('+0.5 mph'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _toggleMode,
                icon: const Icon(Icons.swap_horiz),
                label: Text('Mode: $mode'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => setState(
                    () => selectedPresetIdx = (selectedPresetIdx + 1) % presets.length),
                icon: const Icon(Icons.speed),
                label: Text('Next Preset (${presets[selectedPresetIdx]} mph)'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        // E-STOP BUTTON lives here now
        FilledButton.tonalIcon(
          onPressed: _toggleEstop,
          icon: const Icon(Icons.emergency),
          label: Text(eStop ? 'Reset E-STOP' : 'Activate E-STOP'),
          style: FilledButton.styleFrom(
            backgroundColor: eStop ? Colors.red.shade100 : null,
            foregroundColor: eStop ? Colors.red.shade900 : null,
          ),
        ),
        const SizedBox(height: 12),
        const Text('Tips:', style: TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 4),
        const Text('• Flip camera to demo front/back.\n• E-STOP overlays a red warning screen.'),
      ],
    );
  }

  // ===== Demo Camera Tile (placeholder + 3D flip + scanlines) =====
  Widget _cameraTile() {
    return _DemoCameraCard(
      front: _front,
      onFlip: () => setState(() => _front = !_front),
    );
  }

  void _nudgeSpeed(double delta) {
    final double t =
        (presets[selectedPresetIdx] + delta).clamp(0.0, 20.0).toDouble();
    // Find closest preset index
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

  void _toggleMode() {
    setState(() => mode = (mode == 'Field') ? 'Road' : 'Field');
  }

  void _toggleEstop() {
    setState(() {
      eStop = !eStop;
    });
  }
}

// --- Mode chip
class ModeChip extends StatelessWidget {
  final String mode;
  final VoidCallback onTap;
  const ModeChip({super.key, required this.mode, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(24),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          color: Theme.of(context).colorScheme.secondaryContainer,
        ),
        child: Row(
          children: [
            Icon(Icons.terrain,
                size: 18,
                color: Theme.of(context).colorScheme.onSecondaryContainer),
            const SizedBox(width: 6),
            Text(
              mode,
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSecondaryContainer,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ===== Demo Camera Card (no real camera; animated flip + scanlines) =====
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
    // Trigger flip when front/back changes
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

    return LayoutBuilder(builder: (context, c) {
      return Stack(
        children: [
          // 3D flip content
          AnimatedBuilder(
            animation: _flip,
            builder: (context, _) {
              // 0..0.5 = first face, 0.5..1 = second face
              final showingFront = _flip.value < 0.5 ? widget.front : !widget.front;
              final t = _flip.value;
              final angle = t * pi; // 0..π
              final isSecondHalf = t > 0.5;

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
              label: Text(widget.front ? 'Front camera (demo)' : 'Rear camera (demo)'),
            ),
          ),
        ],
      );
    });
  }
}

class _CameraFace extends StatelessWidget {
  final String label;
  final Color bg;
  final Color accent;
  const _CameraFace({required this.label, required this.bg, required this.accent});

  @override
  Widget build(BuildContext context) {
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: accent.withOpacity(0.25), width: 1.2),
        boxShadow: [
          BoxShadow(
            color: accent.withOpacity(0.15),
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
                  accent.withOpacity(0.10),
                  accent.withOpacity(0.03),
                  accent.withOpacity(0.12),
                ],
              ),
            ),
          ),
          // Center text
          Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.videocam, size: 42, color: accent.withOpacity(0.9)),
                const SizedBox(height: 6),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 28,
                    letterSpacing: 2,
                    fontWeight: FontWeight.bold,
                    color: accent.withOpacity(0.95),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Demo feed (transmitter later)',
                  style: TextStyle(
                    color: accent.withOpacity(0.7),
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
      ..color = Colors.black.withOpacity(0.06)
      ..strokeWidth = 1;

    // Horizontal scanlines moving slowly
    final spacing = 6.0;
    final offset = shift * spacing * 10; // move
    for (double y = -offset; y < size.height + spacing; y += spacing) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }

    // Soft vignette
    final vignette = Paint()
      ..shader = RadialGradient(
        colors: [
          Colors.transparent,
          Colors.black.withOpacity(0.08),
        ],
        stops: const [0.7, 1.0],
      ).createShader(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, vignette);
  }

  @override
  bool shouldRepaint(covariant _ScanlinesPainter oldDelegate) =>
      oldDelegate.shift != shift;
}
