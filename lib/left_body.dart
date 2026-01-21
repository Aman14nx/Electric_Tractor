// lib/left_body.dart ✅ FULL REVISED (FIX: bottom overflow by making whole left rail scroll-safe)
// - Removes the "Column + Spacer" overflow pattern
// - Uses CustomScrollView + SliverFillRemaining so bottom image stays bottom when space exists
// - When space is tight, it scrolls instead of overflowing
//
// NOTE: keep your assets/teams.png in pubspec.yaml or change the fallback asset.

import 'package:flutter/material.dart';
import 'dart:math' as math;

class LeftBody extends StatelessWidget {
  final double speedMph;
  final double linkQuality; // 0..1
  final int selectedPreset; // mph

  final double tempC;

  final String mode; // 'Road' or 'Field'
  final double frontSteerDeg;
  final double? rearSteerDeg;
  final bool isSteering;

  final double? frontLeftSteerDeg;
  final double? frontRightSteerDeg;
  final double? rearLeftSteerDeg;
  final double? rearRightSteerDeg;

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
    final double fl = frontLeftSteerDeg ?? frontSteerDeg;
    final double fr = frontRightSteerDeg ?? frontSteerDeg;
    final double rl = rearLeftSteerDeg ?? (rearSteerDeg ?? frontSteerDeg);
    final double rr = rearRightSteerDeg ?? (rearSteerDeg ?? frontSteerDeg);

    final image = _TeamImagePanel(image: teamImage, caption: imageCaption);

    // ✅ The key fix: DON'T do Column + Spacer (that overflows).
    // Instead: CustomScrollView with slivers.
    // - Tiles are in SliverList
    // - Image is in SliverFillRemaining so it sits at bottom if there is space,
    //   otherwise it becomes scrollable.
    return CustomScrollView(
      physics: const BouncingScrollPhysics(),
      slivers: [
        SliverList(
          delegate: SliverChildListDelegate([
            _Tile(child: _SpeedGlance(speedMph: speedMph)),
            const SizedBox(height: 16),
            _Tile(child: _LinkGlance(linkQuality: linkQuality)),
            const SizedBox(height: 16),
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
          ]),
        ),

        // ✅ Pin-to-bottom behavior *without overflow*
        SliverFillRemaining(
          hasScrollBody: false,
          fillOverscroll: false,
          child: Align(
            alignment: Alignment.bottomCenter,
            child: SizedBox(
              height: 180,
              child: image,
            ),
          ),
        ),
      ],
    );
  }
}

// ---------- Small tiles ----------

class _Tile extends StatelessWidget {
  final Widget child;
  const _Tile({required this.child});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        color: scheme.surfaceContainerLowest,
        border: Border.all(
          color: Theme.of(context).dividerColor.withOpacity(0.5),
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
          child: Text(
            title,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
          ),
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
              style: const TextStyle(
                fontSize: 64,
                fontWeight: FontWeight.bold,
                height: 1,
              ),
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
            Text(
              label,
              style: TextStyle(color: Theme.of(context).colorScheme.primary),
            ),
          ],
        ),
      ],
    );
  }
}

// 🔁 4-way Steering Compass (quad view)
class _SteerCompassQuadGlance extends StatelessWidget {
  final String mode;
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

    final road = mode.toLowerCase() == 'road';
    final hardLimit = road ? 45.0 : 90.0;
    final subtitle =
        road ? '±45° (front axle view)' : '0 / ±90° (4-wheel servo view)';

    double clamp(double v) => v.clamp(-hardLimit, hardLimit).toDouble();

    final fl = clamp(frontLeftDeg);
    final fr = clamp(frontRightDeg);
    final rl = clamp(rearLeftDeg);
    final rr = clamp(rearRightDeg);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionHeader(
          icon: Icons.explore,
          title: 'Steering (${road ? 'Road' : 'Field'})',
          trailing: isSteering
              ? Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: scheme.tertiaryContainer,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    'Steering…',
                    style: TextStyle(color: scheme.onTertiaryContainer),
                  ),
                )
              : null,
        ),
        const SizedBox(height: 8),
        Center(
          child: Text(
            subtitle,
            style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
          ),
        ),
        const SizedBox(height: 10),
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

// Dial painter
class _SteerDialPainter extends CustomPainter {
  final double limitDeg;
  final double frontDeg;
  final double? rearDeg;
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

    canvas.drawCircle(center, radius, base);

    final limitPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6.0
      ..strokeCap = StrokeCap.round
      ..color = scheme.error.withOpacity(0.18);

    final start = -math.pi / 2 - _deg2rad(limitDeg);
    final sweep = _deg2rad(limitDeg * 2);
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius * 0.92),
      start,
      sweep,
      false,
      limitPaint,
    );

    final tickPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0
      ..color = scheme.onSurface.withOpacity(0.6);

    for (int d = -90; d <= 90; d += 15) {
      final ang = -math.pi / 2 + _deg2rad(d.toDouble());
      final major = (d == 0) || (d.abs() == 45) || (d.abs() == 90);
      final len = major ? 14.0 : 8.0;

      final p1 = center + Offset(math.cos(ang), math.sin(ang)) * (radius - len);
      final p2 = center + Offset(math.cos(ang), math.sin(ang)) * radius;
      canvas.drawLine(p1, p2, tickPaint);
    }

    final frontPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4.0
      ..strokeCap = StrokeCap.round
      ..color = scheme.primary;

    final frontAng = -math.pi / 2 + _deg2rad(frontDeg);
    final frontEnd =
        center + Offset(math.cos(frontAng), math.sin(frontAng)) * (radius - 18);
    canvas.drawLine(center, frontEnd, frontPaint);

    if (showRear && rearDeg != null) {
      final rearAng = -math.pi / 2 + _deg2rad(rearDeg!.toDouble());
      final rearEnd =
          center + Offset(math.cos(rearAng), math.sin(rearAng)) * (radius - 26);

      final rearPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.0
        ..color = scheme.secondary.withOpacity(0.9);

      const dash = 6.0;
      const gap = 6.0;
      final total = (rearEnd - center).distance;
      final dir = (rearEnd - center) / total;

      double drawn = 0;
      while (drawn < total) {
        final s = center + dir * drawn;
        final e = center + dir * math.min(drawn + dash, total);
        canvas.drawLine(s, e, rearPaint);
        drawn += dash + gap;
      }
    }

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

// Preset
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

    Color pillColor;
    String status;
    if (tempC < 10) {
      pillColor = Colors.blue.withOpacity(0.18);
      status = 'Cool';
    } else if (tempC > 35) {
      pillColor = Colors.red.withOpacity(0.18);
      status = 'Hot';
    } else {
      pillColor = scheme.primary.withOpacity(0.18);
      status = 'Normal';
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _SectionHeader(icon: Icons.thermostat_auto, title: 'Temperature'),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
                child: _miniStat(label: '°C', value: tempC.toStringAsFixed(1))),
            const SizedBox(width: 8),
            Expanded(
                child: _miniStat(label: '°F', value: tempF.toStringAsFixed(1))),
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
        border: Border.all(color: Colors.black.withOpacity(0.08)),
      ),
      child: Column(
        children: [
          Text(
            value,
            style: const TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w700,
              height: 1,
            ),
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

    final ImageProvider img = image ?? const AssetImage('assets/teams.png');

    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: Stack(
        children: [
          const Positioned.fill(
            child: ColoredBox(color: Colors.transparent),
          ),
          Positioned.fill(
            child: Image(
              image: img,
              fit: BoxFit.cover,
              errorBuilder: (context, _, __) {
                return Container(
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerLowest,
                    border: Border.all(
                      color: Theme.of(context).dividerColor.withOpacity(0.7),
                      width: 1.2,
                    ),
                  ),
                  child: const Center(
                    child: Text(
                      'assets/teams.png',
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
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: Colors.black.withOpacity(0.35),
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
