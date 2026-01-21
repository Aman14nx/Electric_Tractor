// lib/left_body.dart
import 'package:flutter/material.dart';
import 'dart:math' as math;

class LeftBody extends StatelessWidget {
  final double speedMph;
  final double linkQuality; // 0..1
  final int selectedPreset; // e.g., 5 (mph)

  // Temperature (Celsius).
  final double tempC;

  // Mode and steering state
  final String mode; // 'Road' or 'Field'
  /// Current front steering angle in degrees. Negative = left, Positive = right.
  /// Road: expected clamp ±45; Field: may approach ±90.
  final double frontSteerDeg;
  /// Optional rear steering angle (Field mode). If null, UI shows front only.
  final double? rearSteerDeg;
  /// When true, shows a "Steering..." badge to indicate motion (use to avoid collisions).
  final bool isSteering;

  /// Optional per-wheel servo angles (deg).
  /// If null, the UI falls back to [frontSteerDeg]/[rearSteerDeg] so nothing breaks
  /// until true per-servo telemetry is wired.
  final double? frontLeftSteerDeg;
  final double? frontRightSteerDeg;
  final double? rearLeftSteerDeg;
  final double? rearRightSteerDeg;

  // Bottom image slot for team/fun photo (nullable).
  // Pass AssetImage('assets/team.jpg') or NetworkImage('https://...').
  final ImageProvider? teamImage;
  final String? imageCaption;

  const LeftBody({
    super.key,
    required this.speedMph,
    required this.linkQuality,
    required this.selectedPreset,
    required this.mode,
    required this.frontSteerDeg,
    this.rearSteerDeg,
    this.isSteering = false,
    this.tempC = 21.0,
    this.teamImage,
    this.imageCaption,
    this.frontLeftSteerDeg,
    this.frontRightSteerDeg,
    this.rearLeftSteerDeg,
    this.rearRightSteerDeg,
  });

  @override
  Widget build(BuildContext context) {
    // Resolve per-wheel angles with safe fallbacks.
    // This way the UI works immediately, and later you can pass real values.
    final double fl = frontLeftSteerDeg ?? frontSteerDeg;
    final double fr = frontRightSteerDeg ?? frontSteerDeg;
    final double rl = rearLeftSteerDeg ?? (rearSteerDeg ?? frontSteerDeg);
    final double rr = rearRightSteerDeg ?? (rearSteerDeg ?? frontSteerDeg);

    // Build the tiles once
    final tiles = <Widget>[
      _Tile(child: _SpeedGlance(speedMph: speedMph)),
      const SizedBox(height: 16),
      _Tile(child: _LinkGlance(linkQuality: linkQuality)),
      const SizedBox(height: 16),

      // 🔁 New 4-way Steering Compass (replaces single RPM/compass tile)
      _Tile(
        child: _SteerCompassQuadGlance(
          mode: mode,
          isSteering: isSteering,
          frontLeftDeg: fl,
          frontRightDeg: fr,
          rearLeftDeg: rl,
          rearRightDeg: rr,
        ),
      ),

      const SizedBox(height: 16),
      _Tile(child: _PresetGlance(presetMph: selectedPreset)),
      const SizedBox(height: 16),
      _Tile(child: _TemperatureGlance(tempC: tempC)),
      const SizedBox(height: 16),
    ];

    final image = _TeamImagePanel(image: teamImage, caption: imageCaption);

    return LayoutBuilder(
      builder: (context, c) {
        // If we don't have much vertical space, make the left rail scroll.
        if (c.maxHeight.isFinite && c.maxHeight < 720) {
          return SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ...tiles,
                image,
              ],
            ),
          );
        }

        // Tall/normal height: pin the image at the bottom
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ...tiles,
            const Spacer(),
            // Keep image height reasonable so it doesn't stretch too tall
            SizedBox(height: 180, child: image),
          ],
        );
      },
    );
  }
}

// ---------- Small tiles ----------

class _Tile extends StatelessWidget {
  final Widget child;
  const _Tile({required this.child});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        color: Theme.of(context).colorScheme.surfaceContainerLowest,
        border: Border.all(
          color: Theme.of(context).dividerColor.withValues(alpha: 0.5),
        ),
      ),
      child: child,
    );
  }
}

class _SectionHeader extends StatelessWidget {
  final IconData icon;
  final String title;
  final Widget? trailing;
  const _SectionHeader({required this.icon, required this.title, this.trailing});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      children: [
        Icon(icon, size: 22, color: scheme.primary),
        const SizedBox(width: 8),
        Expanded(
          child: Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
        ),
        if (trailing != null) trailing!,
      ],
    );
  }
}

// Speed
class _SpeedGlance extends StatelessWidget {
  final double speedMph;
  const _SpeedGlance({required this.speedMph});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _SectionHeader(icon: Icons.speed, title: 'Speed'),
        const SizedBox(height: 8),
        Center(
          child: FittedBox(
            child: Text(
              speedMph.toStringAsFixed(1),
              style: const TextStyle(fontSize: 64, fontWeight: FontWeight.bold, height: 1),
            ),
          ),
        ),
        const SizedBox(height: 2),
        const Center(child: Text('mph')),
      ],
    );
  }
}

// Link
class _LinkGlance extends StatelessWidget {
  final double linkQuality; // 0..1
  const _LinkGlance({required this.linkQuality});

  @override
  Widget build(BuildContext context) {
    final pct = (linkQuality * 100).round();
    final label = pct > 70 ? 'Good' : (pct > 40 ? 'Fair' : 'Weak');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _SectionHeader(icon: Icons.settings_input_antenna, title: 'Link'),
        const SizedBox(height: 8),
        LinearProgressIndicator(value: linkQuality),
        const SizedBox(height: 6),
        Row(
          children: [
            Text('$pct%'),
            const SizedBox(width: 8),
            Text(label, style: TextStyle(color: Theme.of(context).colorScheme.primary)),
          ],
        ),
      ],
    );
  }
}

// 🔁 4-way Steering Compass (quad view)
class _SteerCompassQuadGlance extends StatelessWidget {
  final String mode; // 'Road' | 'Field'
  final double frontLeftDeg;
  final double frontRightDeg;
  final double rearLeftDeg;
  final double rearRightDeg;
  final bool isSteering;

  const _SteerCompassQuadGlance({
    required this.mode,
    required this.frontLeftDeg,
    required this.frontRightDeg,
    required this.rearLeftDeg,
    required this.rearRightDeg,
    required this.isSteering,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    final bool road = mode.toLowerCase() == 'road';
    final double hardLimit = road ? 45.0 : 90.0; // visual + safety band
    final String subtitle = road
        ? '±45° (front axle view)'
        : '0 / ±90° (4-wheel servo view)';

    double clamp(double v) => v.clamp(-hardLimit, hardLimit).toDouble();

    final double fl = clamp(frontLeftDeg);
    final double fr = clamp(frontRightDeg);
    final double rl = clamp(rearLeftDeg);
    final double rr = clamp(rearRightDeg);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionHeader(
          icon: Icons.explore, // compass icon
          title: 'Steering (${mode == 'Road' ? 'Road' : 'Field'})',
          trailing: isSteering
              ? Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: scheme.tertiaryContainer,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text('Steering…', style: TextStyle(color: scheme.onTertiaryContainer)),
                )
              : null,
        ),
        const SizedBox(height: 8),

        // Small subtitle
        Center(
          child: Text(
            subtitle,
            style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
          ),
        ),
        const SizedBox(height: 10),

        // 2×2 grid of dials: FL / FR / RL / RR
        Row(
          children: [
            Expanded(
              child: _MiniSteerDial(
                label: 'FL',
                angleDeg: fl,
                limitDeg: hardLimit,
                scheme: scheme,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _MiniSteerDial(
                label: 'FR',
                angleDeg: fr,
                limitDeg: hardLimit,
                scheme: scheme,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: _MiniSteerDial(
                label: 'RL',
                angleDeg: rl,
                limitDeg: hardLimit,
                scheme: scheme,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _MiniSteerDial(
                label: 'RR',
                angleDeg: rr,
                limitDeg: hardLimit,
                scheme: scheme,
              ),
            ),
          ],
        ),

        const SizedBox(height: 8),
        Text(
          road
              ? 'Front-axle steering. Commands clamped to ±45° in Road mode.'
              : 'Four-wheel steer. Watch for any servo that lags or sticks vs. the others.',
          style: const TextStyle(fontSize: 12),
        ),
      ],
    );
  }
}

class _MiniSteerDial extends StatelessWidget {
  final String label;
  final double angleDeg;
  final double limitDeg;
  final ColorScheme scheme;

  const _MiniSteerDial({
    required this.label,
    required this.angleDeg,
    required this.limitDeg,
    required this.scheme,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: scheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 4),
        AspectRatio(
          aspectRatio: 1,
          child: CustomPaint(
            painter: _SteerDialPainter(
              limitDeg: limitDeg,
              frontDeg: angleDeg,
              rearDeg: null,
              showRear: false,
              scheme: scheme,
            ),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          '${angleDeg.toStringAsFixed(0)}°',
          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500),
        ),
      ],
    );
  }
}

// 🔁 Original single Steering Compass (kept for reuse if needed)
// Draws a circular dial with tick marks and one (front) or two (rear) needles.
// Mode affects the limit arcs and header text.
class _SteerCompassGlance extends StatelessWidget {
  final String mode; // 'Road' | 'Field'
  final double frontSteerDeg;
  final double? rearSteerDeg;
  final bool isSteering;

  const _SteerCompassGlance({
    required this.mode,
    required this.frontSteerDeg,
    this.rearSteerDeg,
    required this.isSteering,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    final bool road = mode.toLowerCase() == 'road';
    final double hardLimit = road ? 45.0 : 90.0; // visual + safety band
    final String subtitle = road
        ? '±45° (front only)'
        : '0 / ±90° (4-wheel)';

    // Clamp display values to sane ranges so painter doesn’t go wild
    final double f = frontSteerDeg.clamp(-hardLimit, hardLimit);
    final double? r = rearSteerDeg?.clamp(-hardLimit, hardLimit);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionHeader(
          icon: Icons.explore, // compass icon
          title: 'Steering (${mode == 'Road' ? 'Road' : 'Field'})',
          trailing: isSteering
              ? Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: scheme.tertiaryContainer,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text('Steering…', style: TextStyle(color: scheme.onTertiaryContainer)),
                )
              : null,
        ),
        const SizedBox(height: 8),

        // Big number readout
        Center(
          child: Column(
            children: [
              Text(
                '${f.toStringAsFixed(0)}°',
                style: const TextStyle(fontSize: 40, fontWeight: FontWeight.w800, height: 1),
              ),
              Text(
                subtitle,
                style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),

        // Dial
        AspectRatio(
          aspectRatio: 1,
          child: CustomPaint(
            painter: _SteerDialPainter(
              limitDeg: hardLimit,
              frontDeg: f.toDouble(),
              rearDeg: r?.toDouble(),
              showRear: !road && r != null,
              scheme: scheme,
            ),
          ),
        ),

        const SizedBox(height: 8),
        Text(
          road
              ? 'Front axle only. Commands clamped to ±45° in Road mode.'
              : 'Four wheel steer. Commands target 0° & ±90°. Ensure clearance before direction changes.',
          style: const TextStyle(fontSize: 12),
        ),
      ],
    );
  }
}

class _SteerDialPainter extends CustomPainter {
  final double limitDeg; // 45 or 90
  final double frontDeg; // -limit..+limit (display-clamped)
  final double? rearDeg; // optional
  final bool showRear;
  final ColorScheme scheme;

  _SteerDialPainter({
    required this.limitDeg,
    required this.frontDeg,
    required this.rearDeg,
    required this.showRear,
    required this.scheme,
  });

  static double _deg2rad(double d) => d * math.pi / 180.0;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = math.min(size.width, size.height) * 0.46;

    final base = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0
      ..color = scheme.outline;

    // Circle
    canvas.drawCircle(center, radius, base);

    // Limit arc (safety band)
    final limitPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6.0
      ..strokeCap = StrokeCap.round
      ..color = scheme.error.withOpacity(0.18);

    // Draw from -limit to +limit around top (0° at top, clockwise positive)
    final start = -math.pi / 2 - _deg2rad(limitDeg);
    final sweep = _deg2rad(limitDeg * 2);
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius * 0.92),
      start,
      sweep,
      false,
      limitPaint,
    );

    // Tick marks every 15°, longer at 0, ±45, ±90
    final tickPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0
      ..color = scheme.onSurface.withOpacity(0.6);

    for (int d = -90; d <= 90; d += 15) {
      // only draw ticks within the rim (to keep clean)
      final double ang = -math.pi / 2 + _deg2rad(d.toDouble());
      final bool major = (d == 0) || (d.abs() == 45) || (d.abs() == 90);
      final double len = major ? 14 : 8;

      final p1 = center + Offset(math.cos(ang), math.sin(ang)) * (radius - len);
      final p2 = center + Offset(math.cos(ang), math.sin(ang)) * (radius);
      canvas.drawLine(p1, p2, tickPaint);
    }

    // Front needle
    final frontPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4.0
      ..strokeCap = StrokeCap.round
      ..color = scheme.primary;

    final frontAng = -math.pi / 2 + _deg2rad(frontDeg);
    final frontEnd = center + Offset(math.cos(frontAng), math.sin(frontAng)) * (radius - 18);
    canvas.drawLine(center, frontEnd, frontPaint);

    // Rear needle (ghost/dashed)
    if (showRear && rearDeg != null) {
      final rearAng = -math.pi / 2 + _deg2rad(rearDeg!.toDouble());
      final rearEnd = center + Offset(math.cos(rearAng), math.sin(rearAng)) * (radius - 26);

      final rearPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.0
        ..color = scheme.secondary.withOpacity(0.9);

      // simple dashed effect
      const dash = 6.0;
      const gap = 6.0;
      final total = (rearEnd - center).distance;
      final dir = (rearEnd - center) / total;

      double drawn = 0;
      while (drawn < total) {
        final start = center + dir * drawn;
        final end = center + dir * math.min(drawn + dash, total);
        canvas.drawLine(start, end, rearPaint);
        drawn += dash + gap;
      }
    }

    // Center hub
    final hub = Paint()..color = scheme.surfaceContainerHighest;
    canvas.drawCircle(center, 6, hub);
  }

  @override
  bool shouldRepaint(covariant _SteerDialPainter old) {
    return old.frontDeg != frontDeg ||
        old.rearDeg != rearDeg ||
        old.limitDeg != limitDeg ||
        old.showRear != showRear ||
        old.scheme != scheme;
  }
}

// Preset (current target speed preset)
class _PresetGlance extends StatelessWidget {
  final int presetMph;
  const _PresetGlance({required this.presetMph});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _SectionHeader(icon: Icons.tune, title: 'Preset'),
        const SizedBox(height: 8),
        Center(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: scheme.secondaryContainer,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.speed, size: 16),
                const SizedBox(width: 6),
                Text(
                  '$presetMph mph',
                  style: TextStyle(color: scheme.onSecondaryContainer),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 6),
        const Text(
          'Shows the target speed preset.\n(Controls to change it are on the right side.)',
          style: TextStyle(fontSize: 12),
          textAlign: TextAlign.center,
        ),
      ],
    );
  }
}

// Temperature
class _TemperatureGlance extends StatelessWidget {
  final double tempC;
  const _TemperatureGlance({required this.tempC});

  @override
  Widget build(BuildContext context) {
    final tempF = tempC * 9 / 5 + 32;
    final scheme = Theme.of(context).colorScheme;

    // Simple status color: <10°C cool, 10–35°C normal, >35°C hot
    Color pillColor;
    String status;
    if (tempC < 10) {
      pillColor = Colors.blue.withValues(alpha: 0.18);
      status = 'Cool';
    } else if (tempC > 35) {
      pillColor = Colors.red.withValues(alpha: 0.18);
      status = 'Hot';
    } else {
      pillColor = scheme.primary.withValues(alpha: 0.18);
      status = 'Normal';
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _SectionHeader(icon: Icons.thermostat_auto, title: 'Temperature'),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(child: _miniStat(label: '°C', value: tempC.toStringAsFixed(1))),
            const SizedBox(width: 8),
            Expanded(child: _miniStat(label: '°F', value: tempF.toStringAsFixed(1))),
          ],
        ),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: pillColor,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(
            status,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
      ],
    );
  }

  Widget _miniStat({required String label, required String value}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.black.withValues(alpha: 0.08)),
      ),
      child: Column(
        children: [
          Text(
            value,
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700, height: 1),
          ),
          const SizedBox(height: 4),
          Text(label, style: const TextStyle(fontSize: 12)),
        ],
      ),
    );
  }
}

// ----------------------- Bottom team/fun image -----------------------

class _TeamImagePanel extends StatelessWidget {
  final ImageProvider? image;
  final String? caption;

  const _TeamImagePanel({required this.image, required this.caption});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    // Use provided image or fall back to bundled asset.
    final ImageProvider img = image ?? const AssetImage('assets/teams.png');

    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: Stack(
        children: [
          const AspectRatio(
            aspectRatio: 16 / 9,
            child: SizedBox.expand(),
          ),
          // Actual image with a safe error placeholder
          Positioned.fill(
            child: Image(
              image: img,
              fit: BoxFit.cover,
              errorBuilder: (context, _, __) {
                // Visual placeholder if asset/network image fails to load
                return Container(
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerLowest,
                    border: Border.all(
                      color: Theme.of(context).dividerColor.withValues(alpha: 0.7),
                      width: 1.2,
                    ),
                  ),
                  child: const Center(
                    child: Text(
                      'assets/team.jpeg',
                      style: TextStyle(fontSize: 12),
                      textAlign: TextAlign.center,
                    ),
                  ),
                );
              },
            ),
          ),
          if (caption != null && caption!.trim().isNotEmpty)
            Positioned(
              left: 8,
              bottom: 8,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  caption!,
                  style: const TextStyle(color: Colors.white),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
